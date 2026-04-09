output "jenkins_alb_dns_name" {
  value       = aws_lb.jenkins_alb.dns_name
  description = "Use this DNS to access Jenkins"
}

output "jenkins_alb_arn" {
  value = aws_lb.jenkins_alb.arn
}