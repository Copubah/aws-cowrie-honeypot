
output "vpc_id" {
  value = aws_vpc.honeypot.id
}

output "public_subnet_id" {
  value = aws_subnet.public.id
}

output "security_group_id" {
  value = aws_security_group.honeypot.id
}

output "ubuntu_ami_id" {
  value = data.aws_ami.ubuntu.id
}
