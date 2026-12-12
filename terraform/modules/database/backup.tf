# AWS Backup: RDS の自動バックアップとは別に、一元管理の日次バックアップを取る。
# 第 2 フェーズで大阪へコピーするため、枠組みだけ先に用意。dev では既定で作らない。

data "aws_iam_policy_document" "backup_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "backup" {
  count = var.enable_aws_backup ? 1 : 0

  name               = "${local.name}-backup"
  assume_role_policy = data.aws_iam_policy_document.backup_assume.json
}

resource "aws_iam_role_policy_attachment" "backup" {
  count = var.enable_aws_backup ? 1 : 0

  role       = aws_iam_role.backup[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "restore" {
  count = var.enable_aws_backup ? 1 : 0

  role       = aws_iam_role.backup[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

resource "aws_backup_vault" "this" {
  count = var.enable_aws_backup ? 1 : 0

  name = "${local.name}-db"
}

resource "aws_backup_plan" "daily" {
  count = var.enable_aws_backup ? 1 : 0

  name = "${local.name}-db-daily"

  rule {
    rule_name         = "daily"
    target_vault_name = aws_backup_vault.this[0].name
    schedule          = "cron(0 18 * * ? *)" # JST 03:00 に 1 日 1 回。RPO は最大 24 時間

    lifecycle {
      delete_after = var.aws_backup_retention_days
    }
  }
}

resource "aws_backup_selection" "db" {
  count = var.enable_aws_backup ? 1 : 0

  name         = "${local.name}-db"
  plan_id      = aws_backup_plan.daily[0].id
  iam_role_arn = aws_iam_role.backup[0].arn
  resources    = [aws_db_instance.this.arn]
}
