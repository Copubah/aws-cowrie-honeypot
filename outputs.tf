
output "vpc_id" {
  value = module.networking.vpc_id
}

output "public_subnet_id" {
  value = module.networking.public_subnet_id
}

output "security_group_id" {
  value = module.security.security_group_id
}

output "ubuntu_ami_id" {
  value = data.aws_ami.ubuntu.id
}

output "instance_id" {
  description = "EC2 instance ID; use AWS Systems Manager Session Manager for administration"
  value       = module.compute.instance_id
}

output "honeypot_public_ip" {
  description = "Public IPv4 address for Cowrie SSH on port 2222"
  value       = module.compute.public_ip
}
