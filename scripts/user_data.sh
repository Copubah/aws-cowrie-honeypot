#!/bin/bash
set -euxo pipefail

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y docker.io
systemctl enable --now docker
systemctl disable --now ssh.service || true

docker volume create cowrie-logs
docker volume create cowrie-data
docker pull cowrie/cowrie:latest
docker run --detach \
  --name cowrie \
  --restart unless-stopped \
  --publish 22:2222 \
  --volume cowrie-logs:/cowrie/cowrie-git/var/log/cowrie \
  --volume cowrie-data:/cowrie/cowrie-git/var/lib/cowrie \
  cowrie/cowrie:latest
