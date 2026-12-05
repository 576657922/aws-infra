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
