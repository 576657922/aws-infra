variable "prefix" {
  description = "リソース命名の接頭辞（例: pf）"
  type        = string
}

variable "env" {
  description = "環境名（dev / prod）"
  type        = string
}

variable "aws_region" {
  description = "メインリージョン（ダッシュボードのメトリクス参照用）"
  type        = string
  default     = "ap-northeast-1"
}

# ---------- 監視対象（リクエスト経路の順: CloudFront → ALB → ECS → RDS） ----------

variable "cloudfront_distribution_id" {
  description = "CloudFront ディストリビューション ID（us-east-1 の入口 5xx アラームとダッシュボード用）"
  type        = string
}

variable "alb_arn_suffix" {
  description = "internal ALB の arn_suffix（LoadBalancer ディメンション。例: app/pf-dev-alb/xxxx）"
  type        = string
}

variable "target_group_arn_suffix" {
  description = "ALB ターゲットグループの arn_suffix（TargetGroup ディメンション。例: targetgroup/pf-dev-app-tg/xxxx）"
  type        = string
}

variable "ecs_cluster_name" {
  description = "ECS クラスター名"
  type        = string
}

variable "ecs_service_name" {
  description = "ECS サービス名"
  type        = string
}

variable "ecs_log_group_name" {
  description = "ECS コンテナのロググループ名（Logs Insights の保存クエリ用）"
  type        = string
}

variable "waf_log_group_name" {
  description = "us-east-1 の WAF ロググループ名（Logs Insights の保存クエリ用）"
  type        = string
}

variable "db_instance_identifier" {
  description = "RDS インスタンス識別子（DBInstanceIdentifier ディメンション）"
  type        = string
}

# ---------- Slack 通知（Amazon Q Developer in chat applications / 旧 AWS Chatbot） ----------

variable "slack_workspace_id" {
  description = "Slack Workspace ID（例: T0XXXXXXX）。空なら Slack チャネル設定を作らず、2 リージョンの SNS トピックだけ作る"
  type        = string
  default     = ""
}

variable "slack_channel_id" {
  description = "Slack Channel ID（例: C0XXXXXXX）。空なら Slack チャネル設定を作らない"
  type        = string
  default     = ""
}

# ---------- アラームの閾値（本番を想定した既定値。環境ごとに上書き可） ----------

variable "cloudfront_5xx_rate_threshold" {
  description = "CloudFront 5xxErrorRate の閾値（%）"
  type        = number
  default     = 5
}

variable "alb_5xx_count_threshold" {
  description = "ALB の ELB / Target 5xx の 1 分あたり件数の閾値"
  type        = number
  default     = 5
}

variable "alb_latency_p99_threshold_seconds" {
  description = "ALB TargetResponseTime p99 の閾値（秒）"
  type        = number
  default     = 2
}

variable "ecs_cpu_threshold" {
  description = "ECS サービスの CPU 使用率の閾値（%）"
  type        = number
  default     = 80
}

variable "ecs_memory_threshold" {
  description = "ECS サービスのメモリ使用率の閾値（%）"
  type        = number
  default     = 80
}

variable "rds_cpu_threshold" {
  description = "RDS の CPU 使用率の閾値（%）"
  type        = number
  default     = 80
}

variable "rds_free_storage_threshold_bytes" {
  description = "RDS 空きストレージの下限（バイト。既定 2 GiB = 20 GiB の 10%）"
  type        = number
  default     = 2147483648
}

variable "rds_connections_threshold" {
  description = "RDS 接続数の閾値（db.t4g.micro の上限は約 80〜110。既定 60）"
  type        = number
  default     = 60
}
