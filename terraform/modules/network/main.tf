data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_region" "current" {}

data "aws_caller_identity" "current" {}

locals {
  name       = "${var.prefix}-${var.env}"
  region     = data.aws_region.current.region
  account_id = data.aws_caller_identity.current.account_id

  # AZ ID → 序号，比如 { "apne1-az1" = 0, "apne1-az4" = 1 }
  az_index = { for i, id in var.az_ids : id => i }

  # 从 /16 里切 /24：第 3 段 0,1 给 public，10,11 给 app，20,21 给 db
  public_cidrs = { for id, i in local.az_index : id => cidrsubnet(var.vpc_cidr, 8, i) }
  app_cidrs    = { for id, i in local.az_index : id => cidrsubnet(var.vpc_cidr, 8, 10 + i) }
  db_cidrs     = { for id, i in local.az_index : id => cidrsubnet(var.vpc_cidr, 8, 20 + i) }

  # NAT 放在前几个 AZ：1 台就只放第一个 AZ
  nat_az_ids = slice(var.az_ids, 0, var.nat_gateway_count)

  # 每个 AZ 的 app 子网用哪台 NAT：自己 AZ 有就用自己的，没有就用第一台
  nat_for_az = {
    for id in var.az_ids : id => contains(local.nat_az_ids, id) ? id : local.nat_az_ids[0]
  }

  # 这个账号在东京能用的 AZ ID
  usable_az_ids = data.aws_availability_zones.available.zone_ids
}

# ---------- VPC 和大门 ----------

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${local.name}-vpc" }

  lifecycle {
    precondition {
      condition     = alltrue([for id in var.az_ids : contains(local.usable_az_ids, id)])
      error_message = "az_ids 里有这个账号用不了的 AZ ID。"
    }
  }
}

# 默认安全组出厂是“组内互通 + 出站全开”。这里不写任何规则 = 把规则清空，
# 以后每个资源都用自己专门的安全组，不会有人误用默认的。
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.name}-default-sg-do-not-use" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.name}-igw" }
}

# ---------- 三层子网，每层两个 AZ ----------

resource "aws_subnet" "public" {
  for_each = local.public_cidrs

  vpc_id               = aws_vpc.this.id
  cidr_block           = each.value
  availability_zone_id = each.key

  tags = { Name = "${local.name}-public-${each.key}", Tier = "public" }
}

resource "aws_subnet" "app" {
  for_each = local.app_cidrs

  vpc_id               = aws_vpc.this.id
  cidr_block           = each.value
  availability_zone_id = each.key

  tags = { Name = "${local.name}-app-${each.key}", Tier = "private-app" }
}

resource "aws_subnet" "db" {
  for_each = local.db_cidrs

  vpc_id               = aws_vpc.this.id
  cidr_block           = each.value
  availability_zone_id = each.key

  tags = { Name = "${local.name}-db-${each.key}", Tier = "isolated-db" }
}

# ---------- 路由表（每排房子门口的导航牌） ----------

# public：去外网走大门
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.name}-rt-public" }
}

resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "public" {
  for_each = aws_subnet.public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

# app：每个 AZ 一张，去外网先找 NAT
resource "aws_route_table" "app" {
  for_each = local.az_index

  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.name}-rt-app-${each.key}" }
}

resource "aws_route" "app_nat" {
  for_each = aws_route_table.app

  route_table_id         = each.value.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this[local.nat_for_az[each.key]].id
}

resource "aws_route_table_association" "app" {
  for_each = aws_subnet.app

  subnet_id      = each.value.id
  route_table_id = aws_route_table.app[each.key].id
}

# db：故意一条路由都不加，只剩 AWS 自动带的 local（VPC 内部互通）
resource "aws_route_table" "db" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.name}-rt-db" }
}

resource "aws_route_table_association" "db" {
  for_each = aws_subnet.db

  subnet_id      = each.value.id
  route_table_id = aws_route_table.db.id
}
