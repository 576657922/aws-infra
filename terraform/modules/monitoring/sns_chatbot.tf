locals {
  name         = "${var.prefix}-${var.env}"
  enable_slack = var.slack_workspace_id != "" && var.slack_channel_id != ""
}

data "aws_caller_identity" "current" {}

# ==============================================================================
# 1. 2 リージョンの SNS トピック:
#    - 東京（ap-northeast-1）: ALB / ECS / RDS のアラーム
#    - us-east-1: CloudFront のアラーム（アラームは別リージョンの SNS に送れない）
# ==============================================================================

# 注: CloudWatch アラームは AWS 管理キー（alias/aws/sns）で暗号化した SNS トピックには発行できない。
# dev は毎日 destroy するため、2 リージョンに KMS CMK を作ると 7 日間の削除待ちと月額費用が発生する。
# そのため dev ではあえて暗号化せず、.trivyignore.yaml で AVD-AWS-0095 だけを除外する（本番は global/prod の常駐 CMK を使う）。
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
#    東京と us-east-1 の 2 つの SNS トピックを同じ Slack チャネルにつなぐ。Lambda は不要。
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

  # 重要: 東京と us-east-1 の両方のトピックをつながないと、CloudFront のアラームが届かない
  sns_topic_arns = [
    aws_sns_topic.alerts.arn,
    aws_sns_topic.alerts_us_east_1.arn,
  ]

  # チャネルのガードレールポリシーを明示的に絞る（書かないと既定で AdministratorAccess になる）
  guardrail_policy_arns = [
    "arn:aws:iam::aws:policy/CloudWatchReadOnlyAccess",
  ]

  logging_level = "ERROR"

  tags = { Name = "${local.name}-alerts" }
}
