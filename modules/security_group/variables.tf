variable "project_name" {
  description = "Name prefix used for the security group"
  type        = string
}

variable "vpc_id" {
  description = "VPC in which to create the security group"
  type        = string
}

variable "allowed_ssh_cidr" {
  description = "CIDR allowed to connect to administrative SSH"
  type        = string
}
