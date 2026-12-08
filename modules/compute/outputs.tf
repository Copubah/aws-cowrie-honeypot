output "instance_id" {
  description = "ID of the Cowrie EC2 instance"
  value       = aws_instance.honeypot.id
}

output "public_ip" {
  description = "Public IPv4 address used to reach Cowrie"
  value       = aws_instance.honeypot.public_ip
}
