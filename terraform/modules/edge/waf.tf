# ==============================================================================
# AWS WAFv2（us-east-1 に作る必要がある。scope = CLOUDFRONT）:
#   1. AWS マネージドルール 3 つ（IP 評価 / 一般的な Web 攻撃 / 既知の悪性入力）
#   2. 1 IP あたりのレート制限ルール 1 つ
#   3. ログは us-east-1 の CloudWatch Logs へ（名前は aws-waf-logs- で始める必要がある）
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

  # ルール 1: AWS の脅威インテリジェンスに基づく悪性 IP リスト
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

  # ルール 2: 一般的な Web 攻撃（XSS、SQL インジェクション、パストラバーサルなどのコアルールセット）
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

  # ルール 3: 既知の悪性入力（Log4j などの CVE 攻撃パターン）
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

  # ルール 4: 1 IP あたりのレート制限（5 分間で閾値を超えたらブロック）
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

# WAF のロググループ: us-east-1 に作り、名前は aws-waf-logs- で始める
resource "aws_cloudwatch_log_group" "waf" {
  provider = aws.us_east_1

  name              = "aws-waf-logs-${local.name}"
  retention_in_days = var.waf_log_retention_days

  tags = { Name = "aws-waf-logs-${local.name}" }
}

# AWS のログ配信サービスがこのロググループに書き込めるようにする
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
