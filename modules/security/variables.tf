
variable "project_name" {
  description = "Name prefix used for security resources"
  type        = string
}

variable "vpc_id" {
  description = "VPC in which to create the security group"
  type        = string
}

variable "log_group_arn" {
  description = "ARN of the existing Cowrie log group; permissions are scoped to its streams"
  type        = string
}
