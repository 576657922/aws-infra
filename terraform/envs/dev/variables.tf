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

variable "domain_name" {
  description = "dev 环境对外域名（托管区与证书在 global/dev 常驻层）"
  type        = string
  default     = "dev.chinnhouhou.com"
}

variable "waf_rate_limit" {
  description = "WAF 单 IP 每 5 分钟限速阈值（Step 7 压测时可按需调高）"
  type        = number
  default     = 1000
}

variable "slack_workspace_id" {
  description = "Slack Workspace ID（T0XXXXXXX）；留空跳过 Slack 绑定，本地实操填进不入库的 terraform.tfvars"
  type        = string
  default     = ""
}

variable "slack_channel_id" {
  description = "Slack Channel ID（C0XXXXXXX）；留空跳过 Slack 绑定"
  type        = string
  default     = ""
}

variable "fis_disrupt_az_index" {
  description = "Step 7 实验 3 断哪个 AZ（0 = apne1-az1，1 = apne1-az4）"
  type        = number
  default     = 0
}
