variable "prefix" {
  description = "命名前缀"
  type        = string
}

variable "env" {
  description = "环境名（dev / prod）"
  type        = string
}

variable "aws_region" {
  description = "AWS 区域（用于 CloudWatch Logs 配置）"
  type        = string
  default     = "ap-northeast-1"
}

variable "vpc_id" {
  description = "目标 VPC ID"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR（用于放行任务到 VPC DNS 的 53 端口）"
  type        = string
}

variable "app_subnet_ids" {
  description = "private-app 子网 ID 列表（跨 2 个 AZ，供 internal ALB 和 ECS 任务使用）"
  type        = list(string)
}

variable "ecr_repository_url" {
  description = "ECR 镜像仓库 URL（来自 global 常驻层）"
  type        = string
}

variable "initial_image_tag" {
  description = "初始建环境使用的镜像标签（后续由 CI 部署更新，被 ignore_changes 忽略）"
  type        = string
  default     = "v0.1.0"
}

variable "container_port" {
  description = "应用容器监听端口"
  type        = number
  default     = 8080
}

variable "cpu" {
  description = "Fargate 任务 CPU 单位（256 = 0.25 vCPU）"
  type        = string
  default     = "256"
}

variable "memory" {
  description = "Fargate 任务内存（MB）"
  type        = string
  default     = "512"
}

variable "cpu_architecture" {
  description = "Fargate CPU 架构（ARM64 = Graviton，比 X86_64 省约 20%）"
  type        = string
  default     = "ARM64"
}

variable "desired_count" {
  description = "ECS 初始期望任务数（跨 2 AZ 建议至少 2）"
  type        = number
  default     = 2
}

variable "min_capacity" {
  description = "Auto Scaling 最小任务数"
  type        = number
  default     = 2
}

variable "max_capacity" {
  description = "Auto Scaling 最大任务数"
  type        = number
  default     = 6
}

variable "cpu_target_value" {
  description = "Auto Scaling CPU 目标使用率百分比"
  type        = number
  default     = 60
}

variable "log_retention_days" {
  description = "CloudWatch Logs 日志保留天数"
  type        = number
  default     = 7
}

variable "db_host" {
  description = "RDS 数据库连接地址（endpoint）"
  type        = string
}

variable "db_port" {
  description = "RDS 端口"
  type        = number
  default     = 5432
}

variable "db_name" {
  description = "RDS 数据库名"
  type        = string
}

variable "db_secret_arn" {
  description = "RDS 主密码在 Secrets Manager 里的 ARN"
  type        = string
}

variable "db_kms_key_arn" {
  description = "若 Secrets Manager 使用自建 CMK，传入其 ARN 以授予 kms:Decrypt；用默认托管密钥时为 null"
  type        = string
  default     = null
}

variable "db_security_group_id" {
  description = "RDS 安全组 ID（用于限制任务出站 5432 只发往 DB 安全组）"
  type        = string
}

variable "alb_allowed_security_groups" {
  description = "允许访问 internal ALB 80 端口的安全组映射（Step 4 传入 CloudFront VPC Origin 安全组）"
  type        = map(string)
  default     = {}
}

variable "allow_ecs_to_alb" {
  description = "是否放行 ECS 任务访问 internal ALB 80 端口（Step 3 用 ECS Exec 验收时开，Step 4 接 CloudFront 后可关）"
  type        = bool
  default     = true
}

variable "fault_db_500" {
  description = "故障注入开关（Step 12 演示坏版本回滚用）"
  type        = bool
  default     = false
}
