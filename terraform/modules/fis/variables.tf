variable "prefix" {
  description = "项目前缀（如 pf）"
  type        = string
}

variable "env" {
  description = "环境名（dev / prod）"
  type        = string
}

# ---------- 实验对象 ----------

variable "ecs_cluster_name" {
  description = "实验 1 要停任务的 ECS 集群"
  type        = string
}

variable "ecs_service_name" {
  description = "实验 1 只停这个服务里的任务"
  type        = string
}

variable "db_instance_identifier" {
  description = "实验 2 要切主的 RDS 实例（必须是 Multi-AZ 才有效）"
  type        = string
}

variable "app_subnet_ids" {
  description = "private-app 子网 ID 列表（顺序和 az_ids 一致）"
  type        = list(string)
}

variable "disrupt_az_index" {
  description = "实验 3 断哪个 AZ 的 private-app 子网（0 = 第一个 AZ）"
  type        = number
  default     = 0
}

variable "disrupt_duration" {
  description = "实验 3 断网持续多久（ISO 8601，PT5M = 5 分钟）"
  type        = string
  default     = "PT5M"
}

# ---------- 停止条件 ----------

variable "alb_arn_suffix" {
  description = "停止条件告警看哪个 ALB 的错误率"
  type        = string
}

variable "stop_error_rate_threshold" {
  description = "ALB 5xx 占全部请求的百分比，连续 2 分钟超过就中止实验"
  type        = number
  default     = 50
}

variable "alarm_sns_topic_arn" {
  description = "停止条件告警也发到 Slack（传 monitoring 模块的东京 SNS Topic）"
  type        = string
  default     = null
}
