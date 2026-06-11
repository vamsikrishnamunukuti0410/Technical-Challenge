#!/bin/bash
# Setup script for Node A - Swarm Manager
# Usage: sudo bash setup-node-a.sh <NODE_A_PRIVATE_IP> <NODE_A_PUBLIC_IP>

set -e

NODE_A_IP=$1
NODE_A_PUBLIC_IP=$2

if [ -z "$NODE_A_IP" ] || [ -z "$NODE_A_PUBLIC_IP" ]; then
  echo "Usage: sudo bash setup-node-a.sh <NODE_A_PRIVATE_IP> <NODE_A_PUBLIC_IP>"
  exit 1
fi

CERTS_DIR="/home/ubuntu/.docker/certs"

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

echo "=== Generating TLS Certificates ==="
mkdir -p $CERTS_DIR
cd $CERTS_DIR

# CA
openssl genrsa -out ca-key.pem 4096
openssl req -new -x509 -days 365 -key ca-key.pem -sha256 -subj "/CN=docker-ca" -out ca.pem

# Server cert
openssl genrsa -out server-key.pem 4096
openssl req -subj "/CN=$NODE_A_PUBLIC_IP" -sha256 -new -key server-key.pem -out server.csr
echo subjectAltName = IP:$NODE_A_PUBLIC_IP,IP:127.0.0.1 > extfile.cnf
echo extendedKeyUsage = serverAuth >> extfile.cnf
openssl x509 -req -days 365 -sha256 -in server.csr -CA ca.pem -CAkey ca-key.pem -CAcreateserial -out server-cert.pem -extfile extfile.cnf

# Client cert
openssl genrsa -out key.pem 4096
openssl req -subj '/CN=client' -new -key key.pem -out client.csr
echo extendedKeyUsage = clientAuth > extfile-client.cnf
openssl x509 -req -days 365 -sha256 -in client.csr -CA ca.pem -CAkey ca-key.pem -CAcreateserial -out cert.pem -extfile extfile-client.cnf

# Permissions
chmod 0400 ca-key.pem key.pem server-key.pem
chmod 0444 ca.pem server-cert.pem cert.pem
rm -f client.csr server.csr extfile.cnf extfile-client.cnf

echo "=== Starting Docker Daemon with TLS ==="
systemctl stop docker
systemctl stop docker.socket
dockerd --tlsverify \
  --tlscacert=$CERTS_DIR/ca.pem \
  --tlscert=$CERTS_DIR/server-cert.pem \
  --tlskey=$CERTS_DIR/server-key.pem \
  -H=0.0.0.0:2376 \
  -H unix:///var/run/docker.sock &
sleep 5

echo "=== Initializing Docker Swarm ==="
docker swarm init --advertise-addr $NODE_A_IP

echo "=== Creating Overlay Network ==="
docker network create --driver overlay --attachable app-network

echo "=== Starting Consul Server ==="
docker run -d \
  --name consul \
  --network host \
  hashicorp/consul:latest \
  consul agent -server \
  -bootstrap-expect=1 \
  -ui \
  -client=0.0.0.0 \
  -advertise=$NODE_A_IP \
  -bind=0.0.0.0 \
  -data-dir=/tmp/consul

echo "=== Deploying Nginx ==="
docker run -d --name nginx --network app-network nginx

echo "=== Installing ping in nginx container ==="
docker exec nginx apt-get update -y        # ← add these
docker exec nginx apt-get install -y iputils-ping

echo "=== Registering Nginx with Consul ==="
sleep 5
curl -X PUT http://localhost:8500/v1/agent/service/register \
  -H "Content-Type: application/json" \
  -d "{\"Name\": \"nginx\", \"ID\": \"nginx\", \"Address\": \"$NODE_A_IP\", \"Port\": 80}"

echo "=== Node A Setup Complete ==="
echo "Swarm join token:"
docker swarm join-token worker