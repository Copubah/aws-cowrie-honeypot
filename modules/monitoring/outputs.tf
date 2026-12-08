output "log_group_name" {
  description = "CloudWatch log group receiving Cowrie JSON events"
  value       = aws_cloudwatch_log_group.cowrie.name
}

output "log_group_arn" {
  description = "ARN of the Cowrie CloudWatch log group"
  value       = aws_cloudwatch_log_group.cowrie.arn
}

output "sns_topic_arn" {
  description = "SNS topic for CloudWatch alarms"
  value       = aws_sns_topic.alerts.arn
}
