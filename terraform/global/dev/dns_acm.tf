# ==============================================================================
# 常驻层 DNS + ACM 证书：
#   - 托管区放在 global/dev，不随 envs/dev 每日 destroy 删除，避免天天重配 NS 委任
#   - ACM 证书建在 us-east-1（CloudFront 强制要求），DNS 验证自动续期、免费
# ==============================================================================

resource "aws_route53_zone" "dev" {
  name    = var.domain_name
  comment = "Delegated subdomain zone for ${local.name}"

  tags = { Name = var.domain_name }
}

resource "aws_acm_certificate" "dev" {
  provider = aws.us_east_1

  domain_name       = var.domain_name
  validation_method = "DNS"

  # 续期或重建证书时先签新的再删旧的，避免 CloudFront 断链
  lifecycle {
    create_before_destroy = true
  }

  tags = { Name = var.domain_name }
}

# 把 ACM 要求的 DNS 验证 CNAME 记录自动写进 Route 53
resource "aws_route53_record" "acm_validation" {
  for_each = {
    for dvo in aws_acm_certificate.dev.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      type   = dvo.resource_record_type
      record = dvo.resource_record_value
    }
  }

  zone_id         = aws_route53_zone.dev.zone_id
  name            = each.value.name
  type            = each.value.type
  ttl             = 60
  records         = [each.value.record]
  allow_overwrite = true
}

# 等待 AWS 确认 DNS 记录生效并签发证书（首次还没在父域名填 NS 时用 -var enable_acm_validation=false 跳过等待）
resource "aws_acm_certificate_validation" "dev" {
  count    = var.enable_acm_validation ? 1 : 0
  provider = aws.us_east_1

  certificate_arn         = aws_acm_certificate.dev.arn
  validation_record_fqdns = [for r in aws_route53_record.acm_validation : r.fqdn]
}
