locals {
  name = "${var.prefix}-${var.env}"
}

# 1. DB サブネットグループ: RDS を置けるサブネット（2 AZ 以上）
resource "aws_db_subnet_group" "this" {
  name       = "${local.name}-db"
  subnet_ids = var.db_subnet_ids

  tags = { Name = "${local.name}-db" }
}

# 2. DB の SG: 受信のみ、送信なし
# aws_security_group は作成時にデフォルトの「送信すべて許可」を消す。送信ルールも追加しない
resource "aws_security_group" "db" {
  name        = "${local.name}-db"
  description = "RDS PostgreSQL, ingress 5432 from allowed security groups only"
  vpc_id      = var.vpc_id

  tags = { Name = "${local.name}-db" }
}

# 3. 受信ルール: 送信元は CIDR ではなく SG で指定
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

# 4. DB インスタンス本体
resource "aws_db_instance" "this" {
  identifier = "${local.name}-db"

  engine         = "postgres"
  engine_version = var.engine_version
  instance_class = var.instance_class

  # 延長サポート（Extended Support）は既定で有効。標準サポート終了後に自動で延長サポートに入り、
  # vCPU あたり $0.12 / 時間かかる（micro は 2 vCPU で、インスタンス料金の約 10 倍）。
  # 気づかないうちに課金されないよう明示的に無効化
  engine_lifecycle_support = "open-source-rds-extended-support-disabled"

  allocated_storage = var.allocated_storage
  storage_type      = "gp3"

  # 暗号化は作成時にしか有効にできない。kms_key_id が null なら aws/rds を使う
  storage_encrypted = true
  kms_key_id        = var.kms_key_id

  db_name  = var.db_name
  username = var.master_username

  # パスワードは RDS が生成して Secrets Manager に保存。コードにも tfstate にも残らない
  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false
  multi_az               = var.multi_az

  # 自動バックアップ: 保持期間内なら任意の時点に復元できる（PITR）。時刻はすべて UTC
  backup_retention_period = var.backup_retention_days
  backup_window           = "17:00-17:30"         # JST 02:00-02:30
  maintenance_window      = "sun:18:00-sun:18:30" # JST 月曜 03:00-03:30
  copy_tags_to_snapshot   = true

  auto_minor_version_upgrade = true
  apply_immediately          = var.apply_immediately

  deletion_protection       = var.deletion_protection
  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = var.skip_final_snapshot ? null : "${local.name}-db-final"

  tags = { Name = "${local.name}-db" }
}
