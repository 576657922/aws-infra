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
