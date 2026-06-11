output "node_a_public_ip" {
  description = "Public IP of Node A"
  value       = aws_instance.node_a.public_ip
}

output "node_b_public_ip" {
  description = "Public IP of Node B"
  value       = aws_instance.node_b.public_ip
}

output "node_a_private_ip" {
  description = "Private IP of Node A"
  value       = aws_instance.node_a.private_ip
}

output "node_b_private_ip" {
  description = "Private IP of Node B"
  value       = aws_instance.node_b.private_ip
}
