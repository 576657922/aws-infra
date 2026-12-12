variable "prefix" {
  description = "命名の接頭辞（例: pf）"
  type        = string
}

variable "env" {
  description = "環境名（dev / prod）"
  type        = string
}

# ---------- 実験対象 ----------

variable "ecs_cluster_name" {
  description = "実験 1 でタスクを止める ECS クラスター"
  type        = string
}

variable "ecs_service_name" {
  description = "実験 1 ではこのサービスのタスクだけを止める"
  type        = string
}

variable "db_instance_identifier" {
  description = "実験 2 でフェイルオーバーさせる RDS インスタンス（Multi-AZ のみ有効）"
  type        = string
}

variable "app_subnet_ids" {
  description = "private-app サブネット ID のリスト（順序は az_ids と同じ）"
  type        = list(string)
}

variable "disrupt_az_index" {
  description = "実験 3 で分断する AZ の private-app サブネット（0 = 1 つ目の AZ）"
  type        = number
  default     = 0
}

variable "disrupt_duration" {
  description = "実験 3 の分断時間（ISO 8601。PT5M = 5 分）"
  type        = string
  default     = "PT5M"
}

# ---------- 停止条件 ----------

variable "alb_arn_suffix" {
  description = "停止条件のアラームで見る ALB"
  type        = string
}

variable "stop_error_rate_threshold" {
  description = "ALB の 5xx が全リクエストに占める割合（%）。2 分連続で超えたら実験を中止"
  type        = number
  default     = 50
}

variable "alarm_sns_topic_arn" {
  description = "停止条件のアラームも Slack に送る（monitoring モジュールの東京の SNS トピック）"
  type        = string
  default     = null
}
