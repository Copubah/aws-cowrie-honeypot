#!/bin/bash
set -euxo pipefail

export DEBIAN_FRONTEND=noninteractive
systemctl disable --now ssh.socket ssh.service || true
systemctl mask ssh.socket ssh.service

apt-get update
apt-get install -y docker.io wget
systemctl enable --now docker

docker volume create cowrie-logs
docker volume create cowrie-data
docker pull cowrie/cowrie:latest
docker run --detach \
  --name cowrie \
  --restart unless-stopped \
  --cap-drop ALL \
  --security-opt no-new-privileges:true \
  --publish 22:2222 \
  --volume cowrie-logs:/cowrie/cowrie-git/var/log/cowrie \
  --volume cowrie-data:/cowrie/cowrie-git/var/lib/cowrie \
  cowrie/cowrie:latest

wget -q https://amazoncloudwatch-agent.s3.amazonaws.com/ubuntu/amd64/latest/amazon-cloudwatch-agent.deb \
  -O /tmp/amazon-cloudwatch-agent.deb
dpkg -i /tmp/amazon-cloudwatch-agent.deb

install -d -m 0755 /opt/aws/amazon-cloudwatch-agent/etc
cat > /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json <<'CONFIG'
{
  "logs": {
    "logs_collected": {
      "files": {
        "collect_list": [
          {
            "file_path": "/var/lib/docker/volumes/cowrie-logs/_data/cowrie.json",
            "log_group_name": "${cowrie_log_group_name}",
            "log_stream_name": "{instance_id}",
            "timestamp_format": "%Y-%m-%dT%H:%M:%S.%fZ"
          }
        ]
      }
    }
  }
}
CONFIG

/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config -m ec2 \
  -c file:/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json \
  -s
