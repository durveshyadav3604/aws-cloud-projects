variable "project_name" {
  description = "Prefix used for all resource names"
  type        = string
}

variable "retention_days" {
  description = "Number of days to retain CloudWatch log streams. Streams older than this are deleted."
  type        = number
  default     = 30
}

variable "dry_run" {
  description = "When true the Lambda logs what it *would* delete but makes no changes."
  type        = bool
  default     = false
}

variable "log_group_prefix" {
  description = "Only process log groups whose name starts with this prefix. Leave empty to process all groups."
  type        = string
  default     = ""
}

variable "delete_empty_groups" {
  description = "Delete log groups that have no streams remaining after cleanup."
  type        = bool
  default     = true
}

variable "schedule_expression" {
  description = "EventBridge cron/rate expression that triggers the cleanup Lambda."
  type        = string
  default     = "cron(0 1 ? * SUN *)"   # Every Sunday at 01:00 UTC
}

variable "alarm_sns_arns" {
  description = "List of SNS topic ARNs to notify when the cleanup Lambda itself errors."
  type        = list(string)
  default     = []
}
