# 停止条件：ALB 5xx 占比连续 2 分钟超过阈值，就让 FIS 立刻中止实验并还原。
# 阈值故意比监控告警高很多：实验本来就会制造少量错误，那是我们要观察的；
# 只有"错得离谱"时才踩刹车。
resource "aws_cloudwatch_metric_alarm" "stop" {
  alarm_name          = "${local.name}-fis-stop-error-rate"
  alarm_description   = "[FIS stop condition] ALB 5xx rate > ${var.stop_error_rate_threshold}% for 2 min"
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.stop_error_rate_threshold
  evaluation_periods  = 2
  datapoints_to_alarm = 2
  treat_missing_data  = "notBreaching"

  metric_query {
    id          = "rate"
    expression  = "IF(req > 0, 100 * (FILL(elb5xx, 0) + FILL(tgt5xx, 0)) / req, 0)"
    label       = "5xx rate (%)"
    return_data = true
  }

  metric_query {
    id = "elb5xx"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_ELB_5XX_Count"
      stat        = "Sum"
      period      = 60
      dimensions  = { LoadBalancer = var.alb_arn_suffix }
    }
  }

  metric_query {
    id = "tgt5xx"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_Target_5XX_Count"
      stat        = "Sum"
      period      = 60
      dimensions  = { LoadBalancer = var.alb_arn_suffix }
    }
  }

  metric_query {
    id = "req"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "RequestCount"
      stat        = "Sum"
      period      = 60
      dimensions  = { LoadBalancer = var.alb_arn_suffix }
    }
  }

  alarm_actions = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]

  tags = { Name = "${local.name}-fis-stop-error-rate", Severity = "critical" }
}
