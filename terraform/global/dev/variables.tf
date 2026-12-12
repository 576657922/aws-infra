variable "prefix" {
  description = "命名の接頭辞"
  type        = string
}

variable "account_id" {
  description = "dev の AWS アカウント ID"
  type        = string
}

variable "ecr_keep_image_count" {
  description = "ライフサイクルポリシーで残す直近のイメージ数"
  type        = number
  default     = 10
}

variable "domain_name" {
  description = "dev 環境のサブドメイン（親ドメインの NS レコードでこのアカウントの Route 53 に委任）"
  type        = string
  default     = "dev.chinnhouhou.com"
}

variable "enable_acm_validation" {
  description = "ACM の DNS 検証完了を待つか（初回、親ドメインに NS をまだ登録していないときは一時的に false）"
  type        = bool
  default     = true
}
