locals {
  name = "${var.prefix}-${var.env}"
}

# 1. DB 子网组：告诉 RDS 可以放在哪些子网（至少两个 AZ）
resource "aws_db_subnet_group" "this" {
  name       = "${local.name}-db"
  subnet_ids = var.db_subnet_ids

  tags = { Name = "${local.name}-db" }
}

# 2. 数据库的安全组：只开门，不出门
# aws_security_group 新建时会删掉 AWS 默认的“出站全放行”，这里也不加出站规则
resource "aws_security_group" "db" {
  name        = "${local.name}-db"
  description = "RDS PostgreSQL, ingress 5432 from allowed security groups only"
  vpc_id      = var.vpc_id

  tags = { Name = "${local.name}-db" }
}

# 3. 入站规则：来源写安全组，不写 IP 段
resource "aws_vpc_security_group_ingress_rule" "from_allowed" {
  for_each = var.allowed_security_groups

  security_group_id            = aws_security_group.db.id
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  description                  = "PostgreSQL from ${each.key}"

  tags = { Name = "${local.name}-db-from-${each.key}" }
}

# 4. 数据库本体
resource "aws_db_instance" "this" {
  identifier = "${local.name}-db"

  engine         = "postgres"
  engine_version = var.engine_version
  instance_class = var.instance_class

  # 延长支持（Extended Support）默认是开的：官方支持到期后自动进入延长支持，
  # 每个 vCPU 每小时 0.12 美元（micro 有 2 个 vCPU，是实例本身价格的约 10 倍）。
  # 明确关掉，免得不知不觉被收费
  engine_lifecycle_support = "open-source-rds-extended-support-disabled"

  allocated_storage = var.allocated_storage
  storage_type      = "gp3"

  # 加密只能建库时打开。kms_key_id 为 null 时用 aws/rds
  storage_encrypted = true
  kms_key_id        = var.kms_key_id

  db_name  = var.db_name
  username = var.master_username

  # 密码由 RDS 生成，放进 Secrets Manager。代码和 tfstate 里都没有密码
  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false
  multi_az               = var.multi_az

  # 自动备份：保留期内可以恢复到任意时刻（PITR）。时间都是 UTC
  backup_retention_period = var.backup_retention_days
  backup_window           = "17:00-17:30"         # JST 02:00-02:30
  maintenance_window      = "sun:18:00-sun:18:30" # JST 周一 03:00-03:30
  copy_tags_to_snapshot   = true

  auto_minor_version_upgrade = true
  apply_immediately          = var.apply_immediately

  deletion_protection       = var.deletion_protection
  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = var.skip_final_snapshot ? null : "${local.name}-db-final"

  tags = { Name = "${local.name}-db" }
}
