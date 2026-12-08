
output "vpc_id" {
  value = module.network.vpc_id
}

output "public_subnet_id" {
  value = module.network.public_subnet_id
}

output "security_group_id" {
  value = module.security_group.security_group_id
}

output "ubuntu_ami_id" {
  value = data.aws_ami.ubuntu.id
}
