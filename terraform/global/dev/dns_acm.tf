# ==============================================================================
# 常駐層の DNS と ACM 証明書:
#   - ホストゾーンは global/dev に置き、envs/dev の毎日の destroy で消えないようにする（NS 委任の再設定を避ける）
#   - ACM 証明書は us-east-1（CloudFront の要件）。DNS 検証なので自動更新・無料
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

  # 更新・再作成時は新しい証明書を先に作ってから古いものを消し、CloudFront が切れないようにする
  lifecycle {
    create_before_destroy = true
  }

  tags = { Name = var.domain_name }
}

# ACM が求める DNS 検証用 CNAME を Route 53 に自動登録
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

# DNS レコードが有効になり証明書が発行されるまで待つ（初回、親ドメインに NS 未登録なら -var enable_acm_validation=false で待たない）
resource "aws_acm_certificate_validation" "dev" {
  count    = var.enable_acm_validation ? 1 : 0
  provider = aws.us_east_1

  certificate_arn         = aws_acm_certificate.dev.arn
  validation_record_fqdns = [for r in aws_route53_record.acm_validation : r.fqdn]
}
