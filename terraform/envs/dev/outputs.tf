output "vpc_id" {
  value = module.network.vpc_id
}

output "app_subnet_ids" {
  value = module.network.app_subnet_ids
}

output "db_subnet_ids" {
  value = module.network.db_subnet_ids
}

output "nat_gateway_ids" {
  value = module.network.nat_gateway_ids
}

output "flow_log_bucket" {
  value = module.network.flow_log_bucket
}

# 検証結果: db（宛先 IGW）は false、app（宛先インターネット上の IP）は true になるはず
output "reachable_to_igw" {
  value = { for k, a in aws_ec2_network_insights_analysis.to_igw : k => a.path_found }
}

output "db_endpoint" {
  value = module.database.endpoint
}

output "db_master_user_secret_arn" {
  value = module.database.master_user_secret_arn
}

output "ecs_cluster_name" {
  value = module.ecs.cluster_name
}

output "ecs_service_name" {
  value = module.ecs.service_name
}

output "alb_dns_name" {
  value = module.ecs.alb_dns_name
}

output "ecs_log_group_name" {
  value = module.ecs.log_group_name
}

output "app_url" {
  value = module.edge.app_url
}

output "cloudfront_distribution_id" {
  value = module.edge.cloudfront_distribution_id
}

output "cloudfront_domain_name" {
  value = module.edge.cloudfront_domain_name
}

output "waf_log_group_name" {
  value = module.edge.waf_log_group_name
}

output "monitoring_sns_topic_arn" {
  value = module.monitoring.sns_topic_arn
}

output "monitoring_sns_topic_us_east_1_arn" {
  value = module.monitoring.sns_topic_us_east_1_arn
}

output "monitoring_dashboard_name" {
  value = module.monitoring.dashboard_name
}

output "monitoring_slack_channel_arn" {
  value = module.monitoring.slack_channel_configuration_arn
}

output "monitoring_alarm_names" {
  value = module.monitoring.alarm_names
}

output "fis_experiment_template_ids" {
  value = module.fis.experiment_template_ids
}

output "fis_disrupt_subnet_id" {
  value = module.fis.disrupt_subnet_id
}
