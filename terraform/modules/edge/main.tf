locals {
  name      = "${var.prefix}-${var.env}"
  origin_id = "${local.name}-alb-vpc-origin"
}

# AWS 托管缓存策略与回源请求策略（按名称查询，比硬编码 UUID 更直观）
data "aws_cloudfront_cache_policy" "caching_disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_origin_request_policy" "all_viewer_except_host" {
  name = "Managed-AllViewerExceptHostHeader"
}

# ==============================================================================
# 1. CloudFront VPC Origin：让 CloudFront 走私有 ENI 直连 internal ALB，ALB 永不暴露公网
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

  # 销毁时 AWS 释放 VPC Origin ENI 较慢，拉长 delete 超时防止误报
  timeouts {
    create = "20m"
    delete = "20m"
  }

  tags = { Name = local.origin_id }
}

# VPC Origin 建好后，AWS 会在目标 VPC 自动创建 CloudFront-VPCOrigins-Service-SG
# 用 group-name + vpc-id 双重过滤防止多 VPC 歧义，depends_on 确保一次 apply 建完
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

# ALB 唯一入站规则：只放行来自 CloudFront VPC Origin 服务安全组的 80 端口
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
# 2. CloudFront 分配：动态接口 CachingDisabled + 全 HTTP 方法 + 强制 HTTPS + 挂 WAF
# ==============================================================================

# trivy:ignore:AVD-AWS-0010 访问日志留待二期扩展；入口攻击审计已由 WAF CloudWatch Logs（aws-waf-logs-*）覆盖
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

    # 动态 API：放行全部写入方法，同时关闭缓存（CachingDisabled）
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
# 3. Route 53 别名记录（A + AAAA 指向 CloudFront）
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
