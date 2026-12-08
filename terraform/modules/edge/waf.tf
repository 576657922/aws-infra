# ==============================================================================
# AWS WAFv2（必须建在 us-east-1，scope = CLOUDFRONT）：
#   1. 3 组 AWS 托管规则（IP 信誉 / 常见 Web 攻击 / 已知恶意输入）
#   2. 1 条单 IP 速率限制规则
#   3. 日志写进 us-east-1 的 CloudWatch Logs（名称必须以 aws-waf-logs- 开头）
# ==============================================================================

data "aws_caller_identity" "current" {}

resource "aws_wafv2_web_acl" "this" {
  provider = aws.us_east_1

  name        = "${local.name}-cf-waf"
  description = "CloudFront WAF for ${local.name} with AWS Managed Rules and rate limiting"
  scope       = "CLOUDFRONT"

  default_action {
    allow {}
  }

  # 规则 1：AWS 威胁情报恶意 IP 黑名单
  rule {
    name     = "AWSManagedRulesAmazonIpReputationList"
    priority = 10

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesAmazonIpReputationList"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.name}-waf-ip-rep"
      sampled_requests_enabled   = true
    }
  }

  # 规则 2：常见 Web 攻击（XSS、SQL 注入、路径遍历等核心规则集）
  rule {
    name     = "AWSManagedRulesCommonRuleSet"
    priority = 20

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesCommonRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.name}-waf-common"
      sampled_requests_enabled   = true
    }
  }

  # 规则 3：已知恶意输入（Log4j 等 CVE 利用特征）
  rule {
    name     = "AWSManagedRulesKnownBadInputsRuleSet"
    priority = 30

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.name}-waf-bad-inputs"
      sampled_requests_enabled   = true
    }
  }

  # 规则 4：单 IP 速率限制（5 分钟内超过阈值直接 429/403 拦截）
  rule {
    name     = "RateLimitPerIp"
    priority = 40

    action {
      block {}
    }

    statement {
      rate_based_statement {
        limit              = var.waf_rate_limit
        aggregate_key_type = "IP"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.name}-waf-rate-limit"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "${local.name}-cf-waf"
    sampled_requests_enabled   = true
  }

  tags = { Name = "${local.name}-cf-waf" }
}

# WAF 日志组：必须建在 us-east-1，且名称必须以 aws-waf-logs- 开头
resource "aws_cloudwatch_log_group" "waf" {
  provider = aws.us_east_1

  name              = "aws-waf-logs-${local.name}"
  retention_in_days = var.waf_log_retention_days

  tags = { Name = "aws-waf-logs-${local.name}" }
}

# 允许 AWS 日志投递服务往该日志组写 WAF 拦截记录
data "aws_iam_policy_document" "waf_log_policy" {
  statement {
    sid     = "AWSLogDeliveryWrite"
    effect  = "Allow"
    actions = ["logs:CreateLogStream", "logs:PutLogEvents"]

    principals {
      type        = "Service"
      identifiers = ["delivery.logs.amazonaws.com"]
    }

    resources = ["${aws_cloudwatch_log_group.waf.arn}:*"]

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:logs:us-east-1:${data.aws_caller_identity.current.account_id}:*"]
    }
  }
}

resource "aws_cloudwatch_log_resource_policy" "waf" {
  provider = aws.us_east_1

  policy_name     = "${local.name}-waf-log-policy"
  policy_document = data.aws_iam_policy_document.waf_log_policy.json
}

resource "aws_wafv2_web_acl_logging_configuration" "this" {
  provider = aws.us_east_1

  resource_arn            = aws_wafv2_web_acl.this.arn
  log_destination_configs = [aws_cloudwatch_log_group.waf.arn]

  depends_on = [aws_cloudwatch_log_resource_policy.waf]
}
