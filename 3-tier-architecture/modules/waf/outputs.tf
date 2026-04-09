output "waf_arn" {
  value       = aws_wafv2_web_acl.alb_waf.arn
  description = "WAF Web ACL ARN"
}

output "waf_id" {
  value       = aws_wafv2_web_acl.alb_waf.id
  description = "WAF Web ACL ID"
}
