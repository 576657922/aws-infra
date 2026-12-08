output "cloudfront_distribution_id" {
  value = aws_cloudfront_distribution.this.id
}

output "cloudfront_domain_name" {
  value = aws_cloudfront_distribution.this.domain_name
}

output "vpc_origin_id" {
  value = aws_cloudfront_vpc_origin.alb.id
}

output "waf_web_acl_arn" {
  value = aws_wafv2_web_acl.this.arn
}

output "waf_log_group_name" {
  value = aws_cloudwatch_log_group.waf.name
}

output "app_url" {
  value = "https://${var.domain_name}"
}
