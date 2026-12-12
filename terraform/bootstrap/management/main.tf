# 管理账号的 Budget 默认统计整个组织（含 dev/prod）的费用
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

  # 【猜测，文档里没有】预测会超 100% 时提前发一封，忘删 NAT/RDS 时能早一两天发现
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = var.alert_emails
  }
}

# Cost Anomaly Detection：按服务维度监控
# 【注意】新账号 AWS 可能已经自动建了一个 SERVICE 维度的默认 monitor，而这种 monitor 每个账号只能有一个。
# apply 报 limit 相关错误的话，改成 terraform import 现有的 monitor，或者把这里换成 data 引用。
resource "aws_ce_anomaly_monitor" "services" {
  name              = "${var.prefix}-service-monitor"
  monitor_type      = "DIMENSIONAL"
  monitor_dimension = "SERVICE"
}

resource "aws_ce_anomaly_subscription" "email" {
  name             = "${var.prefix}-anomaly-daily"
  frequency        = "DAILY" # 邮件订阅只能 DAILY / WEEKLY，IMMEDIATE 需要 SNS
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

# 计费层面的成本分配标签：不激活的话，Cost Explorer 里按 Env 分组全部显示为“无标签”
# 只对激活之后的费用生效（Step 8 发现 2026-12 的费用全部是 untagged）
resource "aws_ce_cost_allocation_tag" "this" {
  for_each = toset(["Env", "Project", "Layer"])

  tag_key = each.value
  status  = "Active"
}
