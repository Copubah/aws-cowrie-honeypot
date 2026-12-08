#!/usr/bin/env bash
set -uo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
aws_region="${AWS_REGION:-us-east-1}"
log_group="${COWRIE_LOG_GROUP:-/aws/cowrie/cowrie-honeypot}"
pass_count=0
fail_count=0
warning_count=0

pass() {
  printf 'PASS: %s\n' "$1"
  pass_count=$((pass_count + 1))
}

fail() {
  printf 'FAIL: %s\n' "$1"
  fail_count=$((fail_count + 1))
}

warn() {
  printf 'WARNING: %s\n' "$1"
  warning_count=$((warning_count + 1))
}

need_command() {
  if command -v "$1" >/dev/null 2>&1; then
    pass "$1 is installed"
  else
    fail "$1 is required"
  fi
}

need_command aws
need_command nc
need_command python3

if ! command -v aws >/dev/null 2>&1 || ! command -v nc >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  printf '\nTest summary: %s passed, %s failed, %s warnings\n' "$pass_count" "$fail_count" "$warning_count"
  exit 1
fi

if aws sts get-caller-identity --region "$aws_region" >/dev/null 2>&1; then
  pass "AWS credentials work in $aws_region"
else
  fail "AWS authentication failed in $aws_region"
  printf '\nTest summary: %s passed, %s failed, %s warnings\n' "$pass_count" "$fail_count" "$warning_count"
  exit 1
fi

instance_id="${INSTANCE_ID:-}"
public_ip="${HONEYPOT_PUBLIC_IP:-}"
if [[ -z "$instance_id" ]] && command -v terraform >/dev/null 2>&1; then
  instance_id="$(terraform -chdir="$repo_root" output -raw instance_id 2>/dev/null || true)"
fi
if [[ -z "$public_ip" ]] && command -v terraform >/dev/null 2>&1; then
  public_ip="$(terraform -chdir="$repo_root" output -raw honeypot_public_ip 2>/dev/null || true)"
fi

if [[ -z "$instance_id" || -z "$public_ip" ]]; then
  fail "Set INSTANCE_ID and HONEYPOT_PUBLIC_IP or run from a checkout with Terraform outputs"
  printf '\nTest summary: %s passed, %s failed, %s warnings\n' "$pass_count" "$fail_count" "$warning_count"
  exit 1
fi

instance_status="$(aws ec2 describe-instance-status \
  --instance-ids "$instance_id" \
  --include-all-instances \
  --region "$aws_region" \
  --query 'InstanceStatuses[0].[InstanceState.Name,SystemStatus.Status,InstanceStatus.Status]' \
  --output text 2>/dev/null || true)"
if [[ "$instance_status" == $'running\tok\tok' ]]; then
  pass "EC2 is running and both status checks pass"
else
  fail "EC2 state or status checks are not healthy: ${instance_status:-no response}"
fi

ssm_status="$(aws ssm describe-instance-information \
  --filters "Key=InstanceIds,Values=$instance_id" \
  --region "$aws_region" \
  --query 'InstanceInformationList[0].PingStatus' \
  --output text 2>/dev/null || true)"
if [[ "$ssm_status" == "Online" ]]; then
  pass "SSM reports the instance Online"
else
  fail "SSM instance status is ${ssm_status:-unavailable}"
fi

if nc -z -w 5 "$public_ip" 22 >/dev/null 2>&1; then
  pass "TCP port 22 is reachable at $public_ip"
else
  fail "TCP port 22 is not reachable at $public_ip"
fi

if python3 -c 'import paramiko' >/dev/null 2>&1; then
  ssh_output="$(python3 - "$public_ip" <<'PY'
import socket
import sys
import time

import paramiko

host = sys.argv[1]
client = paramiko.SSHClient()
client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
try:
    client.connect(
        host,
        port=22,
        username="soc_test_user",
        password="synthetic-only-not-a-real-password",
        timeout=10,
        banner_timeout=10,
        auth_timeout=10,
        look_for_keys=False,
        allow_agent=False,
    )
    print("PASS: Cowrie accepted synthetic password authentication")
    channel = client.invoke_shell(term="xterm", width=100, height=30)
    time.sleep(1)
    while channel.recv_ready():
        channel.recv(8192)
    channel.send("whoami\nuname -a\n")
    deadline = time.time() + 5
    response = b""
    while time.time() < deadline:
        if channel.recv_ready():
            response += channel.recv(8192)
            if b"Linux" in response:
                break
        time.sleep(0.1)
    if b"soc_test_user" in response and b"Linux" in response:
        print("PASS: interactive Cowrie shell returned harmless simulated command output")
    else:
        print("FAIL: interactive shell did not return expected simulated output")
    channel.close()
except paramiko.AuthenticationException:
    print("FAIL: synthetic password authentication was rejected")
except (paramiko.SSHException, socket.error, TimeoutError) as exc:
    print("FAIL: SSH test error: " + type(exc).__name__ + ": " + str(exc)[:200])
finally:
    client.close()

transport = paramiko.Transport((host, 22))
try:
    transport.start_client(timeout=10)
    key = paramiko.ECDSAKey.generate()
    transport.auth_publickey("soc_test_key_user", key)
    if transport.is_authenticated():
        print("WARNING: Cowrie accepted an ephemeral synthetic public key")
    else:
        print("PASS: synthetic public-key authentication was rejected")
except paramiko.AuthenticationException:
    print("PASS: synthetic public-key authentication was rejected")
except (paramiko.SSHException, socket.error, TimeoutError) as exc:
    print("WARNING: public-key test could not complete: " + type(exc).__name__)
finally:
    transport.close()
PY
  )"
  ssh_test_status=$?
  printf '%s\n' "$ssh_output"
  ssh_passes="$(grep -c '^PASS:' <<<"$ssh_output" || true)"
  ssh_failures="$(grep -c '^FAIL:' <<<"$ssh_output" || true)"
  ssh_warnings="$(grep -c '^WARNING:' <<<"$ssh_output" || true)"
  pass_count=$((pass_count + ssh_passes))
  fail_count=$((fail_count + ssh_failures))
  warning_count=$((warning_count + ssh_warnings))
  if [[ "$ssh_test_status" -ne 0 && "$ssh_failures" -eq 0 ]]; then
    fail "SSH test script failed"
  fi
else
  warn "Python paramiko is not installed; skipping synthetic SSH authentication and shell tests"
fi

remote_script=$(cat <<'REMOTE'
set -eu
inspect=$(sudo docker inspect --format '{{.State.Status}}|{{.HostConfig.RestartPolicy.Name}}|{{json .NetworkSettings.Ports}}' cowrie)
printf 'container_inspect=%s\n' "$inspect"
sudo docker exec cowrie /cowrie/cowrie-env/bin/python3 -c 'import socket; socket.create_connection(("127.0.0.1", 2222), 3).close()'
printf 'container_listener=PASS\n'
sudo python3 - <<'PY'
import glob, json
counts = {}
auth_total = 0
auth_complete = 0
failed = 0
commands = 0
for path in glob.glob("/var/lib/docker/volumes/cowrie-logs/_data/*.json"):
    with open(path, errors="replace") as handle:
        for line in handle:
            try:
                event = json.loads(line)
            except Exception:
                continue
            event_id = event.get("eventid", "unknown")
            counts[event_id] = counts.get(event_id, 0) + 1
            if event_id in ("cowrie.login.failed", "cowrie.login.success"):
                auth_total += 1
                auth_complete += int(bool(event.get("timestamp")) and bool(event.get("src_ip")))
            if event_id == "cowrie.login.failed":
                failed += 1
            if event_id.startswith("cowrie.command."):
                commands += 1
print("auth_events=" + str(auth_total))
print("failed_auth_events=" + str(failed))
print("auth_events_with_timestamp_and_source_ip=" + str(auth_complete))
print("command_events=" + str(commands))
print("event_ids=" + ",".join(sorted(counts)))
PY
REMOTE
)
payload_file="$(mktemp)"
response_file="$(mktemp)"
trap 'rm -f "$payload_file" "$response_file"' EXIT
python3 - "$payload_file" "$instance_id" "$remote_script" <<'PY'
import json, sys
with open(sys.argv[1], "w") as output:
    json.dump({
        "InstanceIds": [sys.argv[2]],
        "DocumentName": "AWS-RunShellScript",
        "TimeoutSeconds": 60,
        "Parameters": {"commands": [sys.argv[3]]},
    }, output)
PY

command_id="$(aws ssm send-command \
  --cli-input-json "file://$payload_file" \
  --region "$aws_region" \
  --query 'Command.CommandId' \
  --output text 2>/dev/null || true)"
if [[ -z "$command_id" || "$command_id" == "None" ]]; then
  fail "Could not run the SSM container and log checks"
else
  command_status=""
  for attempt in $(seq 1 20); do
    command_status="$(aws ssm get-command-invocation \
      --command-id "$command_id" \
      --instance-id "$instance_id" \
      --region "$aws_region" \
      --query Status \
      --output text 2>/dev/null || true)"
    if [[ "$command_status" == "Success" || "$command_status" == "Failed" || "$command_status" == "TimedOut" || "$command_status" == "Cancelled" ]]; then
      break
    fi
    sleep 3
  done
  if [[ "$command_status" == "Success" ]]; then
    aws ssm get-command-invocation \
      --command-id "$command_id" \
      --instance-id "$instance_id" \
      --region "$aws_region" \
      --query StandardOutputContent \
      --output text > "$response_file" 2>/dev/null || true
    if grep -q 'container_inspect=running|unless-stopped' "$response_file"; then
      pass "Cowrie container is running with restart policy unless-stopped"
    else
      fail "Cowrie container state or restart policy is incorrect"
    fi
    if grep -q 'HostPort.*22' "$response_file" && grep -q '2222/tcp' "$response_file"; then
      pass "Docker maps public TCP 22 to container TCP 2222"
    else
      fail "Expected Docker TCP 22 to 2222 mapping was not found"
    fi
    if grep -q 'container_listener=PASS' "$response_file"; then
      pass "Cowrie accepts TCP connections inside the container"
    else
      fail "Cowrie container listener health check failed"
    fi
    auth_events="$(sed -n 's/^auth_events=//p' "$response_file" | head -n 1)"
    failed_events="$(sed -n 's/^failed_auth_events=//p' "$response_file" | head -n 1)"
    complete_events="$(sed -n 's/^auth_events_with_timestamp_and_source_ip=//p' "$response_file" | head -n 1)"
    command_events="$(sed -n 's/^command_events=//p' "$response_file" | head -n 1)"
    if [[ "${auth_events:-0}" -gt 0 ]]; then pass "Cowrie authentication events were recorded"; else fail "No Cowrie authentication events found"; fi
    if [[ "${failed_events:-0}" -gt 0 ]]; then pass "Cowrie failed-authentication events were recorded"; else warn "No failed-authentication event found; inspect test output and userdb behavior"; fi
    if [[ "${complete_events:-0}" -eq "${auth_events:-1}" && "${auth_events:-0}" -gt 0 ]]; then pass "Authentication events include timestamps and source IPs"; else fail "Some authentication events lack timestamps or source IPs"; fi
    if [[ "${command_events:-0}" -gt 0 ]]; then pass "Cowrie command activity was recorded"; else fail "No Cowrie command events found"; fi
  else
    fail "SSM diagnostics ended with status ${command_status:-unknown}"
    aws ssm get-command-invocation --command-id "$command_id" --instance-id "$instance_id" --region "$aws_region" --query StandardErrorContent --output text 2>/dev/null || true
  fi
fi

if aws logs describe-log-streams --log-group-name "$log_group" --region "$aws_region" --max-items 1 >/dev/null 2>&1; then
  pass "CloudWatch log group $log_group is available"
else
  warn "CloudWatch log group $log_group is not available"
fi

printf '\nTest summary: %s passed, %s failed, %s warnings\n' "$pass_count" "$fail_count" "$warning_count"
[[ "$fail_count" -eq 0 ]]
