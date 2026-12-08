module "network" {
  source = "../../modules/network"

  prefix   = var.prefix
  env      = "dev"
  vpc_cidr = "10.10.0.0/16"

  # 写 AZ ID 不写 AZ 名字；避开 apne1-az3
  az_ids = ["apne1-az1", "apne1-az4"]

  nat_gateway_count = var.nat_gateway_count

  # dev 每天 destroy，桶里有日志也要删得掉
  flow_log_force_destroy = true
}

# 从 global/dev 常驻层查找 ECR 镜像仓库（跨层只读引用，不共享 tfstate）
data "aws_ecr_repository" "app" {
  name = "${var.prefix}-dev-app"
}

module "database" {
  source = "../../modules/database"

  prefix        = var.prefix
  env           = "dev"
  vpc_id        = module.network.vpc_id
  db_subnet_ids = module.network.db_subnet_ids

  # 安全组链最后一环：RDS 5432 只认 ECS 任务安全组
  allowed_security_groups = {
    ecs = module.ecs.task_security_group_id
  }

  multi_az = var.db_multi_az

  # dev 每天 destroy：不开删除保护、不留最后快照、改动马上生效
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

  # Step 3 用 ECS Exec 从容器内部 curl internal ALB 验收；Step 4 接 CloudFront 后再关
  allow_ecs_to_alb = true
}
