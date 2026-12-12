module "network" {
  source = "../../modules/network"

  prefix   = var.prefix
  env      = "dev"
  vpc_cidr = "10.10.0.0/16"

  # AZ 名ではなく AZ ID で指定。apne1-az3 は避ける
  az_ids = ["apne1-az1", "apne1-az4"]

  nat_gateway_count = var.nat_gateway_count

  # dev は毎日 destroy するため、ログが残っていてもバケットを消せるようにする
  flow_log_force_destroy = true
}

# 常駐層 global/dev の ECR・Route 53 ホストゾーン・us-east-1 の ACM 証明書を参照する
data "aws_ecr_repository" "app" {
  name = "${var.prefix}-dev-app"
}

data "aws_route53_zone" "dev" {
  name         = var.domain_name
  private_zone = false
}

data "aws_acm_certificate" "dev" {
  provider    = aws.us_east_1
  domain      = var.domain_name
  statuses    = ["ISSUED"]
  most_recent = true
}

module "database" {
  source = "../../modules/database"

  prefix        = var.prefix
  env           = "dev"
  vpc_id        = module.network.vpc_id
  db_subnet_ids = module.network.db_subnet_ids

  # SG 連鎖の最後: RDS の 5432 は ECS タスクの SG からだけ許可
  allowed_security_groups = {
    ecs = module.ecs.task_security_group_id
  }

  multi_az = var.db_multi_az

  # dev は毎日 destroy: 削除保護なし、最終スナップショットなし、変更は即時反映
  deletion_protection = false
  skip_final_snapshot = true
  apply_immediately   = true
}

module "ecs" {
  source = "../../modules/ecs-service"

  prefix             = var.prefix
  env                = "dev"
  vpc_id             = module.network.vpc_id
  vpc_cidr           = module.network.vpc_cidr
  app_subnet_ids     = module.network.app_subnet_ids
  ecr_repository_url = data.aws_ecr_repository.app.repository_url
  initial_image_tag  = var.initial_image_tag
  desired_count      = var.ecs_desired_count

  db_host              = module.database.endpoint
  db_port              = module.database.port
  db_name              = module.database.db_name
  db_secret_arn        = module.database.master_user_secret_arn
  db_security_group_id = module.database.security_group_id

  # Step 4 で CloudFront VPC origin につないだので、タスク → ALB の直接通信は閉じる。ALB の入口は CloudFront の SG のみ
  allow_ecs_to_alb = false
}

module "edge" {
  source = "../../modules/edge"

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  prefix                = var.prefix
  env                   = "dev"
  vpc_id                = module.network.vpc_id
  alb_arn               = module.ecs.alb_arn
  alb_dns_name          = module.ecs.alb_dns_name
  alb_security_group_id = module.ecs.alb_security_group_id
  domain_name           = var.domain_name
  hosted_zone_id        = data.aws_route53_zone.dev.zone_id
  acm_certificate_arn   = data.aws_acm_certificate.dev.arn
  waf_rate_limit        = var.waf_rate_limit
}

module "monitoring" {
  source = "../../modules/monitoring"

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  prefix                     = var.prefix
  env                        = "dev"
  cloudfront_distribution_id = module.edge.cloudfront_distribution_id
  alb_arn_suffix             = module.ecs.alb_arn_suffix
  target_group_arn_suffix    = module.ecs.target_group_arn_suffix
  ecs_cluster_name           = module.ecs.cluster_name
  ecs_service_name           = module.ecs.service_name
  ecs_log_group_name         = module.ecs.log_group_name
  waf_log_group_name         = module.edge.waf_log_group_name
  db_instance_identifier     = module.database.db_instance_identifier

  slack_workspace_id = var.slack_workspace_id
  slack_channel_id   = var.slack_channel_id
}

module "fis" {
  source = "../../modules/fis"

  prefix                 = var.prefix
  env                    = "dev"
  ecs_cluster_name       = module.ecs.cluster_name
  ecs_service_name       = module.ecs.service_name
  db_instance_identifier = module.database.db_instance_identifier
  app_subnet_ids         = module.network.app_subnet_ids
  alb_arn_suffix         = module.ecs.alb_arn_suffix
  alarm_sns_topic_arn    = module.monitoring.sns_topic_arn

  disrupt_az_index = var.fis_disrupt_az_index
}
