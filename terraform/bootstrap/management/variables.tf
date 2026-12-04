variable "prefix" {
  type = string
}

variable "aws_profile" {
  type    = string
  default = "mgmt"
}

variable "account_id" {
  type = string
}

variable "monthly_budget_usd" {
  description = "月度预算上限（美元）"
  type        = number
}

variable "alert_emails" {
  description = "预算和异常告警的收件邮箱"
  type        = list(string)
}

variable "anomaly_threshold_usd" {
  description = "单次异常影响金额超过多少美元才发邮件"
  type        = number
  default     = 5 # 【猜测】月预算 20~30 美元的话，5 美元的异常已经值得看一眼
}
