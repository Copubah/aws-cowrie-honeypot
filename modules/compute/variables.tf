variable "project_name" {
  description = "Name prefix used for compute resources"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
}

variable "ami_id" {
  description = "Ubuntu 24.04 AMI ID"
  type        = string
}

variable "subnet_id" {
  description = "Subnet in which to launch the instance"
  type        = string
}

variable "security_group_id" {
  description = "Security group attached to the instance"
  type        = string
}

variable "instance_profile" {
  description = "IAM instance profile for SSM access"
  type        = string
}

variable "user_data_path" {
  description = "Path to the instance bootstrap script"
  type        = string
}

variable "cowrie_log_group_name" {
  description = "CloudWatch Logs group receiving Cowrie JSON events"
  type        = string
}

variable "root_volume_size" {
  description = "Encrypted root volume size in GiB"
  type        = number
  default     = 20
}
