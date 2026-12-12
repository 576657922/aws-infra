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

# この 4 つの NS レコードを DomainRegistry.com の dev サブドメインに登録すれば委任が完了する
output "hosted_zone_name_servers" {
  value = aws_route53_zone.dev.name_servers
}

output "acm_certificate_arn" {
  value = aws_acm_certificate.dev.arn
}
