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
  description = "月次予算の上限（USD）"
  type        = number
}

variable "alert_emails" {
  description = "予算・異常検知の通知先メールアドレス"
  type        = list(string)
}

variable "anomaly_threshold_usd" {
  description = "1 回の異常の影響額がいくら（USD）を超えたら通知するか"
  type        = number
  default     = 5 # 【推測】月予算 $20〜30 なら、$5 の異常でも確認する価値がある
}
