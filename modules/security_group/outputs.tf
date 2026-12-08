output "security_group_id" {
  description = "ID of the honeypot security group"
  value       = aws_security_group.honeypot.id
}
