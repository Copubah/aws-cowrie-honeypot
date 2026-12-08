variable "project_name" {
  description = "Name prefix used for monitoring resources"
  type        = string
}

variable "instance_id" {
  description = "EC2 instance to monitor with status-check metrics"
  type        = string
}

variable "alert_email" {
  description = "Optional email address subscribed to SNS alerts"
  type        = string
  default     = ""
}

variable "log_retention_days" {
  description = "CloudWatch log retention period in days"
  type        = number
  default     = 30
}

variable "failed_login_threshold" {
  description = "Failed Cowrie logins that trigger an alert in one period"
  type        = number
  default     = 10
}

variable "alarm_period_seconds" {
  description = "Window for failed-login alert aggregation"
  type        = number
  default     = 300
}
