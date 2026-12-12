output "experiment_template_ids" {
  description = "aws fis start-experiment --experiment-template-id に渡す ID"
  value = {
    ecs_stop_task = aws_fis_experiment_template.ecs_stop_task.id
    rds_failover  = aws_fis_experiment_template.rds_failover.id
    az_disrupt    = aws_fis_experiment_template.az_disrupt.id
  }
}

output "disrupt_subnet_id" {
  description = "実験 3 で分断されるサブネット"
  value       = local.disrupt_subnet_id
}

output "stop_alarm_name" {
  value = aws_cloudwatch_metric_alarm.stop.alarm_name
}
