# Docker Swarm Infrastructure with TLS and Consul Service Discovery

## Overview

This Challenge provisions two Docker host machines on AWS and demonstrates:

1. Secure Docker daemon access via mutual TLS
2. Container communication across nodes via Docker overlay network
3. Service discovery using Consul DNS

## Architecture

```
Your Machine (Docker Client)
        |
        | Mutual TLS (port 2376)
        |
   Node A (Swarm Manager)          Node B (Swarm Worker)
   - Docker Daemon (TLS)            - Docker Daemon
   - Consul Server                  - Consul Agent
   - nginx container                - redis container
        |                                   |
        └────────── overlay network ────────┘
                      (app-network)
```

## Prerequisites

- Terraform >= 1.2
- AWS CLI installed and configured with ap-south-1 credentials
- Docker CLI installed locally

---

## Important — Before You Start

### AMI ID

The AMI ID in `terraform/ec2.tf` is for Ubuntu 22.04 in `ap-south-1`:

```
ami-07a00cf47dbbc844c
```

If deploying in a different region:

1. Go to AWS Console → EC2 → Launch Instance
2. Search Ubuntu Server 22.04 LTS
3. Copy the AMI ID for your region
4. Update `ami` in `terraform/ec2.tf`

### AWS Region

Default region is `ap-south-1`. To change, update `terraform/variables.tf`:

```hcl
variable "region" {
  default = "ap-south-1"
}
```

---

## Step 1 — Provision Infrastructure

```bash
cd terraform
terraform init
terraform plan
terraform apply
```

Note the outputs — you will need these throughout:

```
node_a_public_ip  = "x.x.x.x"
node_a_private_ip = "10.0.1.x"
node_b_public_ip  = "x.x.x.x"
node_b_private_ip = "10.0.1.x"
```

The SSH key `docker-nodes-key.pem` is saved in the project root directory.

---

## Step 2 — Fix Key Permissions (Windows only)

```powershell
takeown /F "docker-nodes-key.pem"
icacls "docker-nodes-key.pem" /inheritance:r /grant:r "$($env:USERNAME):(R)"
```

---

## Step 3 — Setup Node A

```bash
# Copy script to Node A
scp -i docker-nodes-key.pem scripts/setup-node-a.sh ubuntu@<NODE_A_PUBLIC_IP>:~

# SSH into Node A
ssh -i docker-nodes-key.pem ubuntu@<NODE_A_PUBLIC_IP>

# Run setup script with Node A private IP and public IP
sudo bash setup-node-a.sh <NODE_A_PRIVATE_IP> <NODE_A_PUBLIC_IP>
```

> **Note:** After the script completes, run `newgrp docker` to apply the docker group without logging out and back in.

At the end of the script you will see:

```
To add a worker to this swarm, run the following command:
    docker swarm join --token SWMTKN-1-xxxx <NODE_A_PRIVATE_IP>:2377
```

**Copy this full token string — needed for Node B setup.**

---

## Step 4 — Setup Node B

Open a new terminal:

```bash
# Copy script to Node B
scp -i docker-nodes-key.pem scripts/setup-node-b.sh ubuntu@<NODE_B_PUBLIC_IP>:~

# SSH into Node B
ssh -i docker-nodes-key.pem ubuntu@<NODE_B_PUBLIC_IP>

# Run setup — pass Node B private IP, Node A private IP, and swarm token
sudo bash setup-node-b.sh <NODE_B_PRIVATE_IP> <NODE_A_PRIVATE_IP> <SWARM_TOKEN>
```

> **Note:** After the script completes, run `newgrp docker`

---

## Step 5 — Copy Client Certificates

Create a certs folder and copy from Node A:

```bash
mkdir certs

scp -i docker-nodes-key.pem ubuntu@<NODE_A_PUBLIC_IP>:/home/ubuntu/.docker/certs/ca.pem certs/
scp -i docker-nodes-key.pem ubuntu@<NODE_A_PUBLIC_IP>:/home/ubuntu/.docker/certs/cert.pem certs/
scp -i docker-nodes-key.pem ubuntu@<NODE_A_PUBLIC_IP>:/home/ubuntu/.docker/certs/key.pem certs/
```

> **Note:** If you get permission denied on key.pem, fix it on Node A first:
>
> ```bash
> chmod 0444 /home/ubuntu/.docker/certs/key.pem
> ```

---

## Step 6 — Connect Docker Client to Node A

**Windows PowerShell:**

```powershell
$env:DOCKER_HOST="tcp://<NODE_A_PUBLIC_IP>:2376"
$env:DOCKER_TLS_VERIFY="1"
$env:DOCKER_CERT_PATH="C:\Users\pc\Desktop\Techincal challenge\certs"
```

**Linux/Mac:**

```bash
export DOCKER_HOST=tcp://<NODE_A_PUBLIC_IP>:2376
export DOCKER_TLS_VERIFY=1
export DOCKER_CERT_PATH=./certs
```

Verify connection:

```bash
docker ps
```

---

## Step 7 — Verify Everything

### Docker client connects to Node A via TLS

```bash
docker ps
```

Expected: shows nginx container running on Node A

### Verify TLS enforcement — connection without certs is rejected

```bash
docker -H tcp://<NODE_A_PUBLIC_IP>:2376 version
```

Expected: `Client sent an HTTP request to an HTTPS server`

### Swarm cluster

```bash
docker node ls
```

Expected: Node A as Leader, Node B as worker

### Overlay network — container communication across nodes

```bash
# Install ping in nginx container
docker exec nginx apt-get update -y
docker exec nginx apt-get install -y iputils-ping

# Ping redis on Node B from nginx on Node A
docker exec nginx ping redis -c 4
```

Expected: successful ping responses from redis container on Node B

### Application level communication

```bash
# Install redis-tools in nginx container
docker exec nginx apt-get install -y redis-tools

# Connect to redis from nginx container
docker exec nginx redis-cli -h redis ping
```

Expected: `PONG`

### Consul DNS resolution

SSH into either node and run:

```bash
dig @127.0.0.1 -p 8600 nginx.service.consul
dig @127.0.0.1 -p 8600 redis.service.consul
```

Expected:

```
nginx.service.consul → <NODE_A_PRIVATE_IP>
redis.service.consul → <NODE_B_PRIVATE_IP>
```

### Access Consul UI via SSH tunnel

```bash
ssh -i docker-nodes-key.pem -L 8500:localhost:8500 ubuntu@<NODE_A_PUBLIC_IP>
```

Open `http://localhost:8500` in browser — both nginx and redis services visible.

---

## Security Notes

- Docker daemon secured with mutual TLS — connections without valid certificates are rejected
- Swarm ports (2377, 7946, 4789) restricted to node-to-node only via security group self-referencing rules
- Consul ports restricted to node-to-node only
- SSH key pair generated by Terraform
- CA private key stays on Node A — never shared or committed to git
- Consul UI accessed via SSH tunnel — not publicly exposed

---

## Cleanup

**Destroy infrastructure:**

```bash
cd terraform
terraform destroy
```

**Delete local files (Windows PowerShell):**

```powershell
Get-ChildItem *.pem | ForEach-Object {
  takeown /F $_.Name
  icacls $_.Name /grant "$($env:USERNAME):F"
  Remove-Item $_.Name -Force
}
Remove-Item certs -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item terraform\terraform.tfstate, terraform\terraform.tfstate.backup -ErrorAction SilentlyContinue -Force
Remove-Item terraform\.terraform -Recurse -Force -ErrorAction SilentlyContinue
```

---

## .gitignore

```
*.pem
certs/
terraform/terraform.tfstate
terraform/terraform.tfstate.backup
terraform/.terraform/
terraform.tfvars
```
