output "ecr_repository_name" {
  value = aws_ecr_repository.app.name
}

output "ecr_repository_url" {
  value = aws_ecr_repository.app.repository_url
}

output "ecr_repository_arn" {
  value = aws_ecr_repository.app.arn
}

output "hosted_zone_id" {
  value = aws_route53_zone.dev.zone_id
}

# 把这 4 条 NS 记录一次性填到 DomainRegistry.com 的 dev 子域名下即可完成委任
output "hosted_zone_name_servers" {
  value = aws_route53_zone.dev.name_servers
}

output "acm_certificate_arn" {
  value = aws_acm_certificate.dev.arn
}
