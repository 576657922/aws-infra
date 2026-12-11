locals {
  name         = "${var.prefix}-${var.env}"
  enable_slack = var.slack_workspace_id != "" && var.slack_channel_id != ""
}

data "aws_caller_identity" "current" {}

# ==============================================================================
# 1. 双区域 SNS Topic：
#    - 东京（ap-northeast-1）：承接 ALB / ECS / RDS 告警
#    - us-east-1：承接 CloudFront 全局指标告警（Alarm 不支持跨区域推 SNS）
# ==============================================================================

# 注：CloudWatch Alarm 无法向 AWS 托管密钥（alias/aws/sns）加密的 SNS Topic 发布消息；
# dev 临时层每天 destroy，若建双区域 KMS CMK 会产生 7 天待删除期与额外月费，
# 因此 dev 刻意留空并在 .trivyignore.yaml 精准豁免 AVD-AWS-0095（生产环境改挂 global/prod 常驻 CMK）。
resource "aws_sns_topic" "alerts" {
  name = "${local.name}-alerts"

  tags = { Name = "${local.name}-alerts" }
}

data "aws_iam_policy_document" "sns_alerts" {
  statement {
    sid    = "AllowAccountOwner"
    effect = "Allow"
    actions = [
      "sns:GetTopicAttributes",
      "sns:SetTopicAttributes",
      "sns:AddPermission",
      "sns:RemovePermission",
      "sns:DeleteTopic",
      "sns:Subscribe",
      "sns:ListSubscriptionsByTopic",
      "sns:Publish",
    ]
    resources = [aws_sns_topic.alerts.arn]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }

  statement {
    sid       = "AllowCloudWatchAlarmsPublish"
    effect    = "Allow"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:cloudwatch:${var.aws_region}:${data.aws_caller_identity.current.account_id}:alarm:*"]
    }
  }
}

resource "aws_sns_topic_policy" "alerts" {
  arn    = aws_sns_topic.alerts.arn
  policy = data.aws_iam_policy_document.sns_alerts.json
}

resource "aws_sns_topic" "alerts_us_east_1" {
  provider = aws.us_east_1

  name = "${local.name}-alerts-us-east-1"

  tags = { Name = "${local.name}-alerts-us-east-1" }
}

data "aws_iam_policy_document" "sns_alerts_us_east_1" {
  statement {
    sid    = "AllowAccountOwner"
    effect = "Allow"
    actions = [
      "sns:GetTopicAttributes",
      "sns:SetTopicAttributes",
      "sns:AddPermission",
      "sns:RemovePermission",
      "sns:DeleteTopic",
      "sns:Subscribe",
      "sns:ListSubscriptionsByTopic",
      "sns:Publish",
    ]
    resources = [aws_sns_topic.alerts_us_east_1.arn]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }

  statement {
    sid       = "AllowCloudWatchAlarmsPublishUsEast1"
    effect    = "Allow"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts_us_east_1.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:cloudwatch:us-east-1:${data.aws_caller_identity.current.account_id}:alarm:*"]
    }
  }
}

resource "aws_sns_topic_policy" "alerts_us_east_1" {
  provider = aws.us_east_1

  arn    = aws_sns_topic.alerts_us_east_1.arn
  policy = data.aws_iam_policy_document.sns_alerts_us_east_1.json
}

# ==============================================================================
# 2. Amazon Q Developer in chat applications（旧 AWS Chatbot）→ Slack
#    将东京与 us-east-1 两个 SNS Topic 同时绑定到同一 Slack 频道，免写 Lambda。
# ==============================================================================

data "aws_iam_policy_document" "chatbot_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["chatbot.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "chatbot" {
  count = local.enable_slack ? 1 : 0

  name               = "${local.name}-q-chat-slack"
  assume_role_policy = data.aws_iam_policy_document.chatbot_assume.json

  tags = { Name = "${local.name}-q-chat-slack" }
}

resource "aws_iam_role_policy_attachment" "chatbot_cw_readonly" {
  count = local.enable_slack ? 1 : 0

  role       = aws_iam_role.chatbot[0].name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchReadOnlyAccess"
}

resource "aws_chatbot_slack_channel_configuration" "alerts" {
  count = local.enable_slack ? 1 : 0

  configuration_name = "${local.name}-alerts"
  iam_role_arn       = aws_iam_role.chatbot[0].arn
  slack_team_id      = var.slack_workspace_id
  slack_channel_id   = var.slack_channel_id

  # 关键：必须同时绑定东京和 us-east-1 两个 SNS Topic，否则 CloudFront 告警收不到
  sns_topic_arns = [
    aws_sns_topic.alerts.arn,
    aws_sns_topic.alerts_us_east_1.arn,
  ]

  # 显式收紧频道护栏策略（不写的话 AWS 默认会挂 AdministratorAccess！）
  guardrail_policy_arns = [
    "arn:aws:iam::aws:policy/CloudWatchReadOnlyAccess",
  ]

  logging_level = "ERROR"

  tags = { Name = "${local.name}-alerts" }
}
