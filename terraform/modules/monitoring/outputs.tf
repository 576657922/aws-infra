output "sns_topic_arn" {
  description = "東京リージョンのアラーム用 SNS トピック ARN（ALB / ECS / RDS）"
  value       = aws_sns_topic.alerts.arn
}

output "sns_topic_us_east_1_arn" {
  description = "us-east-1 のアラーム用 SNS トピック ARN（CloudFront）"
  value       = aws_sns_topic.alerts_us_east_1.arn
}

output "dashboard_name" {
  description = "CloudWatch 全体ダッシュボード名"
  value       = aws_cloudwatch_dashboard.overview.dashboard_name
}

output "slack_channel_configuration_arn" {
  description = "Amazon Q Developer in chat applications の Slack チャネル設定 ARN（Slack ID 未指定なら null）"
  value       = local.enable_slack ? aws_chatbot_slack_channel_configuration.alerts[0].chat_configuration_arn : null
}

output "alarm_names" {
  description = "このモジュールが作るアラーム 12 本の名前（Step 7 の FIS 停止条件や調査スクリプト用）"
  value = {
    cloudfront_5xx            = aws_cloudwatch_metric_alarm.cloudfront_5xx.alarm_name
    alb_elb_5xx               = aws_cloudwatch_metric_alarm.alb_elb_5xx.alarm_name
    alb_target_5xx            = aws_cloudwatch_metric_alarm.alb_target_5xx.alarm_name
    alb_latency_p99           = aws_cloudwatch_metric_alarm.alb_latency_p99.alarm_name
    alb_unhealthy_hosts       = aws_cloudwatch_metric_alarm.alb_unhealthy_hosts.alarm_name
    alb_healthy_hosts_low     = aws_cloudwatch_metric_alarm.alb_healthy_hosts_low.alarm_name
    ecs_cpu_high              = aws_cloudwatch_metric_alarm.ecs_cpu_high.alarm_name
    ecs_memory_high           = aws_cloudwatch_metric_alarm.ecs_memory_high.alarm_name
    ecs_running_below_desired = aws_cloudwatch_metric_alarm.ecs_running_below_desired.alarm_name
    rds_cpu_high              = aws_cloudwatch_metric_alarm.rds_cpu_high.alarm_name
    rds_free_storage_low      = aws_cloudwatch_metric_alarm.rds_free_storage_low.alarm_name
    rds_connections_high      = aws_cloudwatch_metric_alarm.rds_connections_high.alarm_name
  }
}

output "alb_elb_5xx_alarm_arn" {
  description = "ALB ELB 5xx アラームの ARN（Step 7 の FIS 停止条件 / Step 12 のロールバック用）"
  value       = aws_cloudwatch_metric_alarm.alb_elb_5xx.arn
}

output "alb_target_5xx_alarm_arn" {
  description = "ALB Target 5xx アラームの ARN（Step 12 の Blue/Green 自動ロールバック用）"
  value       = aws_cloudwatch_metric_alarm.alb_target_5xx.arn
}
