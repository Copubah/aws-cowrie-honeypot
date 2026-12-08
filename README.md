# AWS Cowrie Honeypot

An internet-facing SSH honeypot built with Terraform, Ubuntu 24.04, Docker, and Cowrie. It is intended for authorized cybersecurity research, defensive monitoring, and SOC analyst training. Cowrie emulates an SSH environment and records attacker interactions inside a container.

> Research system: deploy only in an AWS account and network you control. Do not enter real passwords or personal/customer information. Review the AWS cost implications and Terraform plan before creating resources.

## Project status

The repository contains reusable networking, security, compute, and monitoring modules. The deployed EC2 instance was repaired through SSM after cloud-init failed to stop Ubuntu's socket-activated SSH service. A controlled live test verified Cowrie on TCP 22, a synthetic password login, rejection of a synthetic public key, harmless simulated commands, and persistent JSON events.

CloudWatch Agent configuration, a CloudWatch log group, failed-login and instance alarms, and an SNS topic are now defined in Terraform. These monitoring resources have not been applied to AWS. The current instance is not shipping logs to CloudWatch yet. AWS Budgets and SOC investigation examples remain future work.

## Architecture

```mermaid
flowchart LR
    Internet[SSH scanners] -->|TCP 22| Cowrie[Cowrie container]
    subgraph AWS[ AWS account · us-east-1 ]
        IGW[Internet Gateway] --> Subnet[Public subnet]
        Subnet --> EC2[Ubuntu 24.04 EC2 · t3.micro]
        EC2 --> Docker[Docker]
        Docker --> Cowrie
        Cowrie --> Logs[Persistent Docker volumes]
        Admin[Administrator] -->|AWS Systems Manager| EC2
        Logs -. Terraform configuration .-> CW[CloudWatch Logs · 30-day retention]
        CW -. failed-login metric .-> Alarm[CloudWatch alarms]
        EC2 -. status and CPU .-> Alarm
        Alarm -. Terraform configuration .-> SNS[Optional SNS email alerts]
    end
    EC2 -->|HTTP/HTTPS egress| Internet
```

The networking module creates a VPC, public subnet, Internet Gateway, and route table. The security module permits public TCP port 22 for Cowrie, creates the EC2 role and SSM instance profile, and restricts outbound protocols to TCP 80 and 443. The compute module launches Ubuntu with IMDSv2 required and encrypted EBS storage. The bootstrap script disables both `ssh.service` and `ssh.socket`, then publishes Cowrie's container port 2222 on the instance's TCP port 22. The container runs as UID/GID 999, drops Linux capabilities, and uses `no-new-privileges`.

The monitoring module configures CloudWatch Agent to ship Cowrie's JSON event file, keeps the log group for 30 days, and defines alarms for failed logins, EC2 status checks, and sustained high CPU. Email subscriptions are optional through `alert_email` and require confirmation. The current EC2 instance must receive the updated bootstrap and the Terraform monitoring plan must be applied before these CloudWatch resources work.

Outbound destinations for HTTP and HTTPS are unrestricted. These rules allow bootstrap downloads, SSM connectivity, and image retrieval, but they do not restrict destination IPs. A compromised host could still make outbound web requests; stricter egress controls remain future work.

## Technology and configuration

| Component | Current configuration |
| --- | --- |
| AWS Region | `us-east-1` |
| VPC | `10.0.0.0/16` |
| Public subnet | `10.0.1.0/24` in the first available AZ |
| Operating system | Ubuntu 24.04 LTS AMI from Canonical |
| Instance | `t3.micro`, CPU credit mode `standard` |
| Public listener | TCP `22`, routed to Cowrie in Docker |
| Administration | AWS Systems Manager Session Manager; no SSH ingress rule for management |
| Storage | Encrypted 20 GiB `gp3` root volume; persistent Docker volumes |
| Container | `cowrie/cowrie:latest` with restart policy `unless-stopped` |
| Monitoring | Terraform-configured CloudWatch Logs, metric filters, alarms, and SNS topic; not yet applied |

## Repository layout

```text
.
├── main.tf
├── providers.tf
├── variables.tf
├── outputs.tf
├── terraform.tfvars
├── modules/
│   ├── networking/
│   ├── security/
│   ├── compute/
│   └── monitoring/
└── scripts/
    ├── user_data.sh
    └── test_honeypot.sh
```

Module inputs and outputs are defined in each module's `variables.tf` and `outputs.tf` files. Terraform state is local in this setup.

## Prerequisites

- An AWS account and credentials configured through an AWS-supported credential source such as an AWS CLI profile, environment, or IAM role.
- Terraform `>= 1.5.0` and AWS provider `~> 6.0`.
- AWS CLI v2 for checking credentials and opening an SSM session.
- `nc`, Python 3, and Python Paramiko for the full live test script.
- IAM permissions to create VPC networking, EC2, security groups, IAM roles/profiles, CloudWatch Logs and alarms, and SNS resources.

Do not put AWS access keys in Terraform files, `terraform.tfvars`, or this repository. `terraform.tfvars` is ignored by Git and should contain only non-secret overrides. The current configuration uses local state. State files are ignored by Git but still need protection and backups; use an encrypted, access-controlled remote backend before team or long-term use.

Check the active AWS identity and region before planning:

```bash
aws sts get-caller-identity
aws configure get region
```

Set `us-east-1` as the region if needed:

```bash
aws configure set region us-east-1
```

## Deploy

Clone the repository and enter its directory:

```bash
git clone https://github.com/Copubah/aws-cowrie-honeypot.git
cd aws-cowrie-honeypot
```

Initialize providers and modules, format, and validate:

```bash
terraform init
terraform fmt -recursive
terraform validate
```

Review the complete plan before creating or updating resources:

```bash
terraform plan
```

Check the account, region, resource changes, and costs. Set `alert_email` in your ignored local `terraform.tfvars` if email notifications are wanted. After reviewing and approving the plan, apply it:

```bash
terraform apply
```

The default settings use `us-east-1`, project name `cowrie-honeypot`, `t3.micro`, and no email subscription. After Terraform creates the SNS subscription, confirm its subscription email before expecting notifications.

## Verify the honeypot

Get the public IP and instance ID:

```bash
terraform output -raw honeypot_public_ip
terraform output -raw instance_id
```

Run the automated end-to-end checks:

```bash
./scripts/test_honeypot.sh
```

The script checks AWS authentication, EC2 status checks, SSM registration, public TCP 22, password and ephemeral-key authentication using synthetic values, simulated shell commands, container status/restart policy/port mapping, application-level TCP health, Cowrie event IDs, and timestamp/source-IP fields. It reports CloudWatch log-group availability as a warning if monitoring has not been applied. It does not print captured credentials.

For a manual SSH test, use a made-up username and password:

```bash
ssh -o PreferredAuthentications=password \
  -o PubkeyAuthentication=no \
  root@$(terraform output -raw honeypot_public_ip)
```

Cowrie presents a simulated shell. Try harmless commands such as `whoami`, `uname -a`, `ls`, or `cat /etc/passwd`; these commands should be interpreted by Cowrie and recorded in Cowrie's event log, not executed on the Ubuntu host.

The SSH host key changed when the endpoint switched from Ubuntu SSH to Cowrie. Remove the old local `known_hosts` entry, then compare the scanned key fingerprint with the Cowrie key verified through SSM before connecting:

```bash
ssh-keygen -R <honeypot-public-ip>
ssh-keyscan -t ed25519 <honeypot-public-ip> 2>/dev/null | ssh-keygen -lf -
```

### Live test results

Verified on 2026-12-08 against the EC2 instance supplied for this project:

| Check | Result |
| --- | --- |
| EC2 state and AWS status checks | Passed |
| SSM registration | Online |
| VPC route and public subnet | Internet Gateway route present; subnet maps public IPv4 |
| Security group | Inbound TCP 22 only; outbound TCP 80 and 443 |
| IMDSv2 and EBS encryption | Required and enabled |
| Host SSH service and socket | Inactive and masked |
| Cowrie container | Running as UID/GID 999, restart policy `unless-stopped`, all capabilities dropped |
| Docker listener mapping | Host TCP 22 to container TCP 2222 |
| Synthetic password authentication | Accepted by Cowrie |
| Synthetic public-key authentication | Rejected by Cowrie |
| Harmless simulated commands | `whoami` and `uname -a` returned Cowrie output and were logged |
| Event metadata | Authentication events included timestamps and source IP fields |
| Persistent event data | JSON events remained available after container recreation |
| Current Cowrie ED25519 host key | `SHA256:aNwx3Aw9xj017gSj0cPg6G1qJ6Qiv2m2AMjv4XmisnQ` |
| CloudWatch log group | Not present; monitoring has not been applied |

The automated script run reported 17 passes, zero failures, and one warning for the missing CloudWatch log group. `terraform fmt -check -recursive`, shell syntax checks, and `terraform validate` passed. The read-only plan proposed eight resources to add and one in-place EC2 update, with zero destroys. Terraform apply was not run.

## Administration and log analysis

Open an administrative shell through Systems Manager Session Manager:

```bash
aws ssm start-session \
  --target "$(terraform output -raw instance_id)" \
  --region us-east-1
```

On the instance, check Docker and the Cowrie event-file directory. The minimal Cowrie image has no shell utilities such as `ls`, so use Python inside the container:

```bash
sudo docker ps
sudo docker inspect cowrie
sudo docker exec cowrie /cowrie/cowrie-env/bin/python3 -c 'import os; print(os.listdir("/cowrie/cowrie-git/var/log/cowrie"))'
```

Cowrie's event and session data are stored in `cowrie-logs` and `cowrie-data` Docker volumes on the encrypted root disk. These volumes persist across container recreation and instance reboot. The deployed instance has not yet received the CloudWatch Agent configuration. After the monitoring configuration is applied and bootstrap is completed, use:

```bash
aws logs tail /aws/cowrie/cowrie-honeypot --since 1h --region us-east-1
```

Cowrie JSON events include event IDs, timestamps, and source IPs. Review failed/successful logins, attempted usernames, command events, session duration, and repeated payloads. Treat captured credentials and commands as sensitive research data. The CloudWatch log group is configured for 30-day retention; local Docker volumes currently have no rotation policy.

## Monitoring and alerting

The Terraform monitoring module defines:

- A CloudWatch Logs group at `/aws/cowrie/<project_name>` with 30-day retention.
- CloudWatch Agent collection of `cowrie.json` from the persistent Docker log volume.
- A metric filter and alarm for 10 failed logins within five minutes.
- An EC2 instance status-check alarm and a CPU alarm for utilization above 85 percent across two five-minute periods.
- An SNS topic for alarm and recovery notifications, with an optional email subscription.

Monitoring is configured in code but is not deployed to the current AWS account. The agent's log group, IAM permissions, metric filters, alarms, and topic require Terraform apply. Memory metrics are not collected to avoid extra custom metrics. Failed-login event data may contain fake passwords used by attackers; restrict access to the log group.

## Security considerations

- The only inbound security group rule is public TCP 22 for the Cowrie listener. The host SSH service and socket are masked; administer through SSM.
- The EC2 role uses `AmazonSSMManagedInstanceCore`. Terraform adds narrowly scoped CloudWatch Logs permissions for the Cowrie log stream.
- IMDSv2 is required, the EBS volume is encrypted, and the container runs as UID/GID 999 with Linux capabilities dropped and privilege escalation disabled.
- Outbound access is limited to TCP 80 and 443 but allowed to every IPv4 destination. The host can still make outbound web requests; destination restrictions and stronger containment are outstanding work.
- Do not connect the honeypot to production networks, mount the Docker socket into Cowrie, add real credentials, or run attacker-provided commands on the host.
- Protect Terraform state and captured logs. Avoid storing real customer information.
- AWS Budgets are not configured. Set an account budget independently and monitor AWS Billing while the lab runs.

## Costs

Approximate baseline for 730 hours in `us-east-1`, before taxes, data transfer, CloudWatch log volume, and account credits:

| Resource | Estimate per month | Assumption |
| --- | ---: | --- |
| `t3.micro` EC2 | $7.59 | Linux On-Demand at $0.0104/hour |
| Public IPv4 | $3.65 | $0.005/hour while allocated |
| 20 GiB `gp3` EBS | $1.60 | $0.08/GiB-month; baseline IOPS/throughput |
| Three standard CloudWatch alarms | About $0.30 | $0.10 per alarm metric-month |
| Failed-login custom metric | About $0.30 | One standard custom metric |
| Baseline subtotal | About $13.44 | Excludes logs, data transfer, and notification delivery |

CloudWatch Logs ingestion is $0.50/GB in the first paid tier in US East, with separate storage charges. Actual log volume depends on scanning and attacker activity. SNS email delivery is free for the first 1,000 notifications per month, then charged by delivery volume. T3 CPU-credit mode is `standard`, so sustained use above baseline is throttled rather than billed as surplus credits. Account credits and current prices can change the bill. See [AWS EC2 T3 pricing](https://aws.amazon.com/ec2/instance-types/t3/), [EBS pricing](https://aws.amazon.com/ebs/pricing/), [public IPv4 pricing](https://aws.amazon.com/vpc/pricing/), [CloudWatch pricing](https://aws.amazon.com/cloudwatch/pricing/), and [SNS pricing](https://aws.amazon.com/sns/faqs/).

The read-only Terraform plan proposed 8 resources to add and 1 in-place EC2 update, with no destroys. The EC2 update changes user data; Terraform may stop/start the instance to update it, interrupting service and potentially changing its public IPv4 address. No Terraform apply was run. Review a fresh plan before applying.

## Cleanup

Use the same checkout and Terraform state used to deploy the environment:

```bash
terraform plan -destroy
terraform destroy
```

Review and confirm the destroy operation. Do not delete the state file before destroying resources; if state is lost, Terraform can no longer track them normally. Afterward, check AWS for orphaned resources and Billing for remaining charges.

## Recommended next steps for SOC use

1. Review and apply monitoring changes when ready, configure `alert_email`, and confirm the SNS subscription.
2. Add AWS Budget configuration and a local log-volume rotation policy.
3. Tighten egress destinations before higher-risk research.
4. Build investigation exercises around timeline reconstruction, credential reuse patterns, command sequences, and repeated source infrastructure. Avoid exposing raw credentials in analyst reports.

## Disclaimer

This project is for authorized cybersecurity research, defensive monitoring, and education. You are responsible for complying with applicable laws, AWS policies, and data-protection requirements.
