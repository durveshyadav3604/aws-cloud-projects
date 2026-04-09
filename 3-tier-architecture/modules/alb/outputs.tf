output "alb_target_group_arn_suffix" {
  value = aws_lb_target_group.alb_target_group.arn_suffix
}

output "application_load_balancer_dns_name" {
  value = aws_lb.application_load_balancer.dns_name
}

output "application_load_balancer" {
  value = aws_lb.application_load_balancer
}

output "application_load_balancer_zone_id" {
  value = aws_lb.application_load_balancer.zone_id
}

output "alb_arn_suffix" {
  value = aws_lb.application_load_balancer.arn_suffix
}
output "alb_target_group_arn" {
  value = aws_lb_target_group.alb_target_group.arn         # full ARN → for ASG
}
output "alb_arn" {
  value = aws_lb.application_load_balancer.arn
}