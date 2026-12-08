variable "prefix" {
  description = "命名前缀"
  type        = string
}

variable "account_id" {
  description = "dev AWS 账号 ID"
  type        = string
}

variable "ecr_keep_image_count" {
  description = "生命周期策略保留最近几个镜像版本"
  type        = number
  default     = 10
}

variable "domain_name" {
  description = "dev 环境子域名（通过父域名 NS 记录委任到本账号 Route 53）"
  type        = string
  default     = "dev.chinnhouhou.com"
}

variable "enable_acm_validation" {
  description = "是否等待 ACM DNS 证书验证完成（首次建托管区还没去父域名填 NS 时临时传 false）"
  type        = bool
  default     = true
}
