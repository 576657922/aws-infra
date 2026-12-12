variable "prefix" {
  description = "命名の接頭辞（例: pf）"
  type        = string
}

variable "env" {
  description = "環境名: dev または prod"
  type        = string
}

variable "vpc_id" {
  description = "DB 用 SG を作る VPC"
  type        = string
}

variable "db_subnet_ids" {
  description = "isolated-db 層のサブネット（2 AZ 以上）"
  type        = list(string)

  validation {
    condition     = length(var.db_subnet_ids) >= 2
    error_message = "DB サブネットグループには 2 AZ 以上のサブネットが必要です。"
  }
}

# key は任意の名前（例: ecs）、value は SG ID。
# list ではなく map にする理由: SG と DB を同じ apply で作るときは ID がまだ決まっていないが、
# key は固定なので、for_each が plan の時点でルールの数を決められる。
variable "allowed_security_groups" {
  description = "5432 への接続を許可する送信元 SG。Step 2 時点では ECS がないので空の map"
  type        = map(string)
  default     = {}
}

variable "engine_version" {
  description = "PostgreSQL のバージョン。メジャーのみ指定し、マイナーは RDS が自動で上げる"
  type        = string
  default     = "17"
}

variable "instance_class" {
  description = "インスタンスクラス。t4g は Graviton（ARM）で同クラスでは最安"
  type        = string
  default     = "db.t4g.micro"
}

variable "allocated_storage" {
  description = "ストレージサイズ（GB）"
  type        = number
  default     = 20
}

variable "db_name" {
  description = "作成時に一緒に作るデータベース名"
  type        = string
  default     = "app"
}

variable "master_username" {
  description = "マスターユーザー名。パスワードはここになく、RDS が生成して Secrets Manager に保存する"
  type        = string
  default     = "dbadmin"
}

variable "multi_az" {
  description = "true = 別 AZ に同期スタンバイを置く（prod）、false = 1 台（dev）"
  type        = bool
  default     = false
}

variable "kms_key_id" {
  description = "ストレージ暗号化の KMS キー ARN。null = AWS 管理キー aws/rds（dev）"
  type        = string
  default     = null
}

variable "backup_retention_days" {
  description = "RDS 自動バックアップの保持日数（この期間内なら PITR 可能）"
  type        = number
  default     = 7
}

variable "deletion_protection" {
  description = "削除保護。prod は true"
  type        = bool
  default     = true
}

variable "skip_final_snapshot" {
  description = "削除時に最終スナップショットを取らない。dev は true（毎日の destroy でスナップショットが溜まるため）"
  type        = bool
  default     = false
}

variable "apply_immediately" {
  description = "変更をすぐ反映するか（dev）、メンテナンスウィンドウまで待つか（prod）"
  type        = bool
  default     = false
}

variable "enable_aws_backup" {
  description = "AWS Backup で日次バックアップを別に取る。dev は既定で無効、prod は有効"
  type        = bool
  default     = false
}

variable "aws_backup_retention_days" {
  description = "AWS Backup の日次バックアップの保持日数"
  type        = number
  default     = 7
}
