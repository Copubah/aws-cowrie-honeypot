output "security_group_id" {
  description = "ID of the honeypot security group"
  value       = aws_security_group.honeypot.id
}

output "instance_profile_name" {
  description = "Instance profile granting SSM management access"
  value       = aws_iam_instance_profile.instance.name
}
