
variable "project_name" {
  description = "Name prefix used for security resources"
  type        = string
}

variable "vpc_id" {
  description = "VPC in which to create the security group"
  type        = string
}
