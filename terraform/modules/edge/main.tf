locals {
  name      = "${var.prefix}-${var.env}"
  origin_id = "${local.name}-alb-vpc-origin"
}

# AWS 管理のキャッシュポリシーとオリジンリクエストポリシー（UUID 直書きより分かりやすいよう名前で参照）
data "aws_cloudfront_cache_policy" "caching_disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_origin_request_policy" "all_viewer_except_host" {
  name = "Managed-AllViewerExceptHostHeader"
}

# ==============================================================================
# 1. CloudFront VPC origin: CloudFront がプライベート ENI 経由で internal ALB に接続する。ALB は公開しない
# ==============================================================================

resource "aws_cloudfront_vpc_origin" "alb" {
  vpc_origin_endpoint_config {
    name                   = local.origin_id
    arn                    = var.alb_arn
    http_port              = 80
    https_port             = 443
    origin_protocol_policy = "http-only"

    origin_ssl_protocols {
      items    = ["TLSv1.2"]
      quantity = 1
    }
  }

  # 削除時に VPC origin の ENI 解放が遅いため、delete のタイムアウトを延ばす
  timeouts {
    create = "20m"
    delete = "20m"
  }

  tags = { Name = local.origin_id }
}

# VPC origin を作ると、AWS が対象 VPC に CloudFront-VPCOrigins-Service-SG を自動で作る
# group-name と vpc-id の両方で絞って複数 VPC での取り違えを防ぎ、depends_on で 1 回の apply で作り切る
data "aws_security_group" "cloudfront_vpc_origins" {
  filter {
    name   = "group-name"
    values = ["CloudFront-VPCOrigins-Service-SG"]
  }

  filter {
    name   = "vpc-id"
    values = [var.vpc_id]
  }

  depends_on = [aws_cloudfront_vpc_origin.alb]
}

# ALB の唯一の受信ルール: CloudFront VPC origin の SG からの 80 番だけ
resource "aws_vpc_security_group_ingress_rule" "alb_from_cloudfront" {
  security_group_id            = var.alb_security_group_id
  referenced_security_group_id = data.aws_security_group.cloudfront_vpc_origins.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  description                  = "HTTP from CloudFront VPC Origins service SG only"

  tags = { Name = "${local.name}-alb-from-cloudfront" }
}

# ==============================================================================
# 2. CloudFront ディストリビューション: 動的 API なので CachingDisabled、全 HTTP メソッド、HTTPS 強制、WAF 適用
# ==============================================================================

# trivy:ignore:AVD-AWS-0010 アクセスログは第 2 フェーズで対応。入口の攻撃の記録は WAF の CloudWatch Logs（aws-waf-logs-*）でカバー
resource "aws_cloudfront_distribution" "this" {
  enabled         = true
  is_ipv6_enabled = true
  http_version    = "http2and3"
  price_class     = "PriceClass_200"
  comment         = "${local.name} edge distribution via VPC Origin"
  aliases         = [var.domain_name]
  web_acl_id      = aws_wafv2_web_acl.this.arn

  origin {
    domain_name = var.alb_dns_name
    origin_id   = local.origin_id

    vpc_origin_config {
      vpc_origin_id            = aws_cloudfront_vpc_origin.alb.id
      origin_keepalive_timeout = 5
      origin_read_timeout      = 30
    }
  }

  default_cache_behavior {
    target_origin_id       = local.origin_id
    viewer_protocol_policy = "redirect-to-https"
    compress               = true

    # 動的 API: 書き込み系メソッドも通し、キャッシュは無効（CachingDisabled）
    allowed_methods          = ["DELETE", "GET", "HEAD", "OPTIONS", "PATCH", "POST", "PUT"]
    cached_methods           = ["GET", "HEAD"]
    cache_policy_id          = data.aws_cloudfront_cache_policy.caching_disabled.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.all_viewer_except_host.id
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = var.acm_certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  tags = { Name = "${local.name}-cf" }
}

# ==============================================================================
# 3. Route 53 のエイリアスレコード（A と AAAA を CloudFront へ）
# ==============================================================================

resource "aws_route53_record" "alias_a" {
  zone_id = var.hosted_zone_id
  name    = var.domain_name
  type    = "A"

  alias {
    name                   = aws_cloudfront_distribution.this.domain_name
    zone_id                = aws_cloudfront_distribution.this.hosted_zone_id
    evaluate_target_health = false
  }
}

resource "aws_route53_record" "alias_aaaa" {
  zone_id = var.hosted_zone_id
  name    = var.domain_name
  type    = "AAAA"

  alias {
    name                   = aws_cloudfront_distribution.this.domain_name
    zone_id                = aws_cloudfront_distribution.this.hosted_zone_id
    evaluate_target_health = false
  }
}
