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

module "database" {
  source = "../../modules/database"

  prefix        = var.prefix
  env           = "dev"
  vpc_id        = module.network.vpc_id
  db_subnet_ids = module.network.db_subnet_ids

  # Step 3 建好 ECS 后改成 { ecs = <ECS 任务的安全组 ID> }
  allowed_security_groups = {}

  multi_az = var.db_multi_az

  # dev 每天 destroy：不开删除保护、不留最后快照、改动马上生效
  deletion_protection = false
  skip_final_snapshot = true
  apply_immediately   = true
}
