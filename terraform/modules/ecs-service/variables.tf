variable "prefix" {
  description = "命名の接頭辞"
  type        = string
}

variable "env" {
  description = "環境名（dev / prod）"
  type        = string
}

variable "aws_region" {
  description = "AWS リージョン（CloudWatch Logs の設定用）"
  type        = string
  default     = "ap-northeast-1"
}

variable "vpc_id" {
  description = "対象の VPC ID"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR（タスクから VPC DNS の 53 番への通信許可に使う）"
  type        = string
}

variable "app_subnet_ids" {
  description = "private-app サブネット ID のリスト（2 AZ。internal ALB と ECS タスクが使う）"
  type        = list(string)
}

variable "ecr_repository_url" {
  description = "ECR リポジトリ URL（常駐層 global から）"
  type        = string
}

variable "initial_image_tag" {
  description = "初回構築時のイメージタグ（以後は CI のデプロイで更新し、ignore_changes で無視）"
  type        = string
  default     = "v0.1.0"
}

variable "container_port" {
  description = "アプリコンテナの待ち受けポート"
  type        = number
  default     = 8080
}

variable "cpu" {
  description = "Fargate タスクの CPU ユニット（256 = 0.25 vCPU）"
  type        = string
  default     = "256"
}

variable "memory" {
  description = "Fargate タスクのメモリ（MB）"
  type        = string
  default     = "512"
}

variable "cpu_architecture" {
  description = "Fargate の CPU アーキテクチャ（ARM64 = Graviton。X86_64 より約 20% 安い）"
  type        = string
  default     = "ARM64"
}

variable "desired_count" {
  description = "ECS の初期タスク数（2 AZ に分散するため 2 以上を推奨）"
  type        = number
  default     = 2
}

variable "min_capacity" {
  description = "Auto Scaling の最小タスク数"
  type        = number
  default     = 2
}

variable "max_capacity" {
  description = "Auto Scaling の最大タスク数"
  type        = number
  default     = 6
}

variable "cpu_target_value" {
  description = "Auto Scaling の CPU 目標使用率（%）"
  type        = number
  default     = 60
}

variable "log_retention_days" {
  description = "CloudWatch Logs の保持日数"
  type        = number
  default     = 7
}

variable "db_host" {
  description = "RDS の接続先（エンドポイント）"
  type        = string
}

variable "db_port" {
  description = "RDS のポート"
  type        = number
  default     = 5432
}

variable "db_name" {
  description = "RDS のデータベース名"
  type        = string
}

variable "db_secret_arn" {
  description = "RDS マスターパスワードの Secrets Manager ARN"
  type        = string
}

variable "db_kms_key_arn" {
  description = "Secrets Manager がカスタマー管理キーを使う場合はその ARN（kms:Decrypt を付与）。AWS 管理キーなら null"
  type        = string
  default     = null
}

variable "db_security_group_id" {
  description = "RDS の SG ID（タスクの 5432 送信先を DB の SG に限定するため）"
  type        = string
}

variable "alb_allowed_security_groups" {
  description = "internal ALB の 80 番への接続を許可する SG の map（Step 4 で CloudFront VPC origin の SG を渡す）"
  type        = map(string)
  default     = {}
}

variable "allow_ecs_to_alb" {
  description = "ECS タスクから internal ALB の 80 番への通信を許可するか（Step 3 の ECS Exec 検証用。Step 4 以降は無効）"
  type        = bool
  default     = true
}

variable "fault_db_500" {
  description = "障害注入スイッチ（Step 12 の不良バージョンのロールバック実演用）"
  type        = bool
  default     = false
}
