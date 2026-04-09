output "rds_db_endpoint" {
    value = aws_db_instance.db_instance.endpoint
}
output "db_identifier" {
  value = aws_db_instance.db_instance.id
}
output "db_instance_id" {
  value = aws_db_instance.db_instance.id
}

output "read_replica_id" {
  value = aws_db_instance.read_replica.id
}
output "rds_instance_class" {
  value       = aws_db_instance.db_instance.instance_class
  description = "Current instance class — change var.db_instance_class to right-size"
}

output "performance_insights_url" {
  value = "https://console.aws.amazon.com/rds/home#performance-insights-v20206:/resourceId/${aws_db_instance.db_instance.resource_id}/startTime"
}

output "right_sizing_dashboard" {
  value = "https://console.aws.amazon.com/cost-management/home#/rightsizing/rds"
}