output "lambda_function_arn" {
  description = "ARN of the log-cleanup Lambda"
  value       = aws_lambda_function.log_cleanup.arn
}

output "lambda_function_name" {
  description = "Name of the log-cleanup Lambda"
  value       = aws_lambda_function.log_cleanup.function_name
}

output "iam_role_arn" {
  description = "IAM role used by the log-cleanup Lambda"
  value       = aws_iam_role.log_cleanup.arn
}

output "event_rule_arn" {
  description = "EventBridge rule that triggers the cleanup Lambda"
  value       = aws_cloudwatch_event_rule.weekly.arn
}
