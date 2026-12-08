variable "prefix" {
  type = string
}

variable "account_id" {
  type = string
}

variable "nat_gateway_count" {
  description = "dev 平时 1 台省钱；Step 7 做 AZ 故障演练时临时改成 2"
  type        = number
  default     = 1
}

variable "enable_reachability_check" {
  description = "apply 时顺便跑 Reachability Analyzer（每次分析约 0.1 美元）"
  type        = bool
  default     = true
}

variable "db_multi_az" {
  description = "dev 平时 false；Step 7 做故障切换演练时临时改成 true"
  type        = bool
  default     = false
}

variable "initial_image_tag" {
  description = "初始建环境拉取的 ECR 镜像标签（首次 push 镜像后用此标签启动）"
  type        = string
  default     = "v0.1.0"
}

variable "ecs_desired_count" {
  description = "ECS 初始任务数（跨 2 AZ 默认 2）"
  type        = number
  default     = 2
}
