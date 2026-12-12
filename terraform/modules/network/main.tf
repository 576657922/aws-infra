data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_region" "current" {}

data "aws_caller_identity" "current" {}

locals {
  name       = "${var.prefix}-${var.env}"
  region     = data.aws_region.current.region
  account_id = data.aws_caller_identity.current.account_id

  # AZ ID → 連番。例: { "apne1-az1" = 0, "apne1-az4" = 1 }
  az_index = { for i, id in var.az_ids : id => i }

  # /16 から /24 を切り出す。第 3 オクテット 0,1 = public、10,11 = app、20,21 = db
  public_cidrs = { for id, i in local.az_index : id => cidrsubnet(var.vpc_cidr, 8, i) }
  app_cidrs    = { for id, i in local.az_index : id => cidrsubnet(var.vpc_cidr, 8, 10 + i) }
  db_cidrs     = { for id, i in local.az_index : id => cidrsubnet(var.vpc_cidr, 8, 20 + i) }

  # NAT は先頭の AZ から置く。1 台なら最初の AZ だけ
  nat_az_ids = slice(var.az_ids, 0, var.nat_gateway_count)

  # 各 AZ の app サブネットが使う NAT。同じ AZ にあればそれを、なければ 1 台目を使う
  nat_for_az = {
    for id in var.az_ids : id => contains(local.nat_az_ids, id) ? id : local.nat_az_ids[0]
  }

  # このアカウントが東京で使える AZ ID
  usable_az_ids = data.aws_availability_zones.available.zone_ids
}

# ---------- VPC と Internet Gateway ----------

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${local.name}-vpc" }

  lifecycle {
    precondition {
      condition     = alltrue([for id in var.az_ids : contains(local.usable_az_ids, id)])
      error_message = "az_ids に、このアカウントで使えない AZ ID が含まれています。"
    }
  }
}

# デフォルト SG は初期状態で「グループ内通信可 + 送信すべて許可」。ルールを書かない = ルールを空にする。
# 各リソースは専用の SG を使い、デフォルト SG を誤って使わないようにする。
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.name}-default-sg-do-not-use" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.name}-igw" }
}

# ---------- 3 層のサブネット（各層 2 AZ） ----------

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

# ---------- ルートテーブル ----------

# public: インターネットへは IGW 経由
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

# app: AZ ごとに 1 つ。インターネットへは NAT 経由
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

# db: あえてルートを追加しない。自動で入る local（VPC 内通信）だけ
resource "aws_route_table" "db" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.name}-rt-db" }
}

resource "aws_route_table_association" "db" {
  for_each = aws_subnet.db

  subnet_id      = each.value.id
  route_table_id = aws_route_table.db.id
}
