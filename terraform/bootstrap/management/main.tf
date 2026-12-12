# 管理アカウントの Budget は既定で組織全体（dev / prod を含む）の費用を集計する
resource "aws_budgets_budget" "monthly" {
  name         = "${var.prefix}-monthly-cost"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = var.alert_emails
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = var.alert_emails
  }

  # 【推測・ドキュメント記載なし】予測で 100% を超えそうなときに事前通知。NAT / RDS の消し忘れに 1〜2 日早く気づける
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = var.alert_emails
  }
}

# Cost Anomaly Detection: サービス単位で監視
# 【注意】新しいアカウントでは SERVICE 単位の既定モニターが自動作成されていることがあり、このモニターは 1 アカウントに 1 つまで。
# apply で上限エラーが出たら、既存モニターを terraform import するか data 参照に切り替える。
resource "aws_ce_anomaly_monitor" "services" {
  name              = "${var.prefix}-service-monitor"
  monitor_type      = "DIMENSIONAL"
  monitor_dimension = "SERVICE"
}

resource "aws_ce_anomaly_subscription" "email" {
  name             = "${var.prefix}-anomaly-daily"
  frequency        = "DAILY" # メール通知は DAILY / WEEKLY のみ。IMMEDIATE には SNS が必要
  monitor_arn_list = [aws_ce_anomaly_monitor.services.arn]

  dynamic "subscriber" {
    for_each = var.alert_emails
    content {
      type    = "EMAIL"
      address = subscriber.value
    }
  }

  threshold_expression {
    dimension {
      key           = "ANOMALY_TOTAL_IMPACT_ABSOLUTE"
      match_options = ["GREATER_THAN_OR_EQUAL"]
      values        = [tostring(var.anomaly_threshold_usd)]
    }
  }
}

# コスト配分タグ: 有効化しないと Cost Explorer で Env 別に見たときに全額「タグなし」になる
# 有効化した後の費用にだけ反映される（Step 8 で 2026-12 分が全額 untagged だと判明）
resource "aws_ce_cost_allocation_tag" "this" {
  for_each = toset(["Env", "Project", "Layer"])

  tag_key = each.value
  status  = "Active"
}
