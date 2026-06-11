#!/bin/bash
# Setup script for Node B - Swarm Worker
# Usage: sudo bash setup-node-b.sh <NODE_B_PRIVATE_IP> <NODE_A_PRIVATE_IP> <SWARM_TOKEN>

set -e

NODE_B_IP=$1
NODE_A_IP=$2
SWARM_TOKEN=$3

if [ -z "$NODE_B_IP" ] || [ -z "$NODE_A_IP" ] || [ -z "$SWARM_TOKEN" ]; then
  echo "Usage: sudo bash setup-node-b.sh <NODE_B_PRIVATE_IP> <NODE_A_PRIVATE_IP> <SWARM_TOKEN>"
  exit 1
fi

echo "=== Installing Docker ==="
apt-get update -y
apt-get install -y ca-certificates curl gnupg
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
chmod a+r /etc/apt/keyrings/docker.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null
apt-get update -y
apt-get install -y docker-ce docker-ce-cli containerd.io
usermod -aG docker ubuntu
newgrp docker

echo "=== Joining Docker Swarm ==="
docker swarm join --token $SWARM_TOKEN $NODE_A_IP:2377

echo "=== Starting Consul Agent ==="
docker run -d \
  --name consul \
  --network host \
  hashicorp/consul:latest \
  consul agent \
  -client=0.0.0.0 \
  -advertise=$NODE_B_IP \
  -bind=0.0.0.0 \
  -data-dir=/tmp/consul \
  -retry-join=$NODE_A_IP

echo "=== Deploying Redis ==="
docker run -d --name redis --network app-network redis

echo "=== Registering Redis with Consul ==="
sleep 5
curl -X PUT http://localhost:8500/v1/agent/service/register \
  -H "Content-Type: application/json" \
  -d "{\"Name\": \"redis\", \"ID\": \"redis\", \"Address\": \"$NODE_B_IP\", \"Port\": 6379}"

echo "=== Node B Setup Complete ==="