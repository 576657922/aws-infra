variable "prefix" {
  description = "项目前缀，用于统一资源命名（如 pf）"
  type        = string
}

variable "env" {
  description = "环境名（dev / prod）"
  type        = string
}

variable "aws_region" {
  description = "主区域（用于 Dashboard 指标查询配置）"
  type        = string
  default     = "ap-northeast-1"
}

# ---------- 监控目标标识（沿请求链路：CloudFront → ALB → ECS → RDS） ----------

variable "cloudfront_distribution_id" {
  description = "CloudFront 分配 ID（用于 us-east-1 入口 5xx 告警与 Dashboard）"
  type        = string
}

variable "alb_arn_suffix" {
  description = "internal ALB 的 arn_suffix（LoadBalancer 维度，形如 app/pf-dev-alb/xxxx）"
  type        = string
}

variable "target_group_arn_suffix" {
  description = "ALB 目标组的 arn_suffix（TargetGroup 维度，形如 targetgroup/pf-dev-app-tg/xxxx）"
  type        = string
}

variable "ecs_cluster_name" {
  description = "ECS 集群名称"
  type        = string
}

variable "ecs_service_name" {
  description = "ECS 服务名称"
  type        = string
}

variable "ecs_log_group_name" {
  description = "ECS 容器日志组名称（用于预存 Logs Insights 查询）"
  type        = string
}

variable "waf_log_group_name" {
  description = "us-east-1 WAF 日志组名称（用于预存 Logs Insights 查询）"
  type        = string
}

variable "db_instance_identifier" {
  description = "RDS 实例标识符（DBInstanceIdentifier 维度）"
  type        = string
}

# ---------- Slack 通知（Amazon Q Developer in chat applications / 旧 AWS Chatbot） ----------

variable "slack_workspace_id" {
  description = "Slack Workspace ID（形如 T0XXXXXXX）；留空则跳过 Slack 频道配置，保留双区域 SNS Topic"
  type        = string
  default     = ""
}

variable "slack_channel_id" {
  description = "Slack Channel ID（形如 C0XXXXXXX）；留空则跳过 Slack 频道配置"
  type        = string
  default     = ""
}

# ---------- 告警阈值（提供生产参考默认值，可按环境覆写） ----------

variable "cloudfront_5xx_rate_threshold" {
  description = "CloudFront 5xxErrorRate 告警阈值（百分比）"
  type        = number
  default     = 5
}

variable "alb_5xx_count_threshold" {
  description = "ALB ELB/Target 5xx 每分钟累计次数阈值"
  type        = number
  default     = 5
}

variable "alb_latency_p99_threshold_seconds" {
  description = "ALB TargetResponseTime p99 阈值（秒）"
  type        = number
  default     = 2
}

variable "ecs_cpu_threshold" {
  description = "ECS 服务 CPU 使用率告警阈值（百分比）"
  type        = number
  default     = 80
}

variable "ecs_memory_threshold" {
  description = "ECS 服务内存使用率告警阈值（百分比）"
  type        = number
  default     = 80
}

variable "rds_cpu_threshold" {
  description = "RDS CPU 使用率告警阈值（百分比）"
  type        = number
  default     = 80
}

variable "rds_free_storage_threshold_bytes" {
  description = "RDS 剩余存储空间下限阈值（字节，默认 2 GiB，对应 20 GiB 实例的 10%）"
  type        = number
  default     = 2147483648
}

variable "rds_connections_threshold" {
  description = "RDS 数据库连接数上限阈值（db.t4g.micro 约 80〜110 上限，默认 60）"
  type        = number
  default     = 60
}
