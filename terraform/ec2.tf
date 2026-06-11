# Generate SSH key pair
resource "tls_private_key" "ssh_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "nodes" {
  key_name   = "docker-nodes-key"
  public_key = tls_private_key.ssh_key.public_key_openssh
}

# Save private key locally
resource "local_file" "private_key" {
  content         = tls_private_key.ssh_key.private_key_pem
  filename        = "${path.module}/../docker-nodes-key.pem"
  file_permission = "0400"
}


resource "aws_instance" "node_a" {
  ami                    = "ami-07a00cf47dbbc844c"
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.nodes_sg.id]
  key_name               = aws_key_pair.nodes.key_name

  tags = {
    Name = "Node-A"
  }
}


resource "aws_instance" "node_b" {
  ami                    = "ami-07a00cf47dbbc844c"
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.nodes_sg.id]
  key_name               = aws_key_pair.nodes.key_name

  tags = {
    Name = "Node-B"
  }

}
