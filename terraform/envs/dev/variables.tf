variable "prefix" {
  type = string
}

variable "account_id" {
  type = string
}

variable "nat_gateway_count" {
  description = "dev は通常 1 台で節約。Step 7 の AZ 障害試験のときだけ 2"
  type        = number
  default     = 1
}

variable "enable_reachability_check" {
  description = "apply 時に Reachability Analyzer も実行する（1 回の分析で約 $0.1）"
  type        = bool
  default     = true
}

variable "db_multi_az" {
  description = "dev は通常 false。Step 7 のフェイルオーバー試験のときだけ true"
  type        = bool
  default     = false
}

variable "initial_image_tag" {
  description = "環境の初回構築時に使う ECR イメージのタグ"
  type        = string
  default     = "v0.1.0"
}

variable "ecs_desired_count" {
  description = "ECS の初期タスク数（2 AZ に分散するため既定 2）"
  type        = number
  default     = 2
}

variable "domain_name" {
  description = "dev 環境の公開ドメイン（ホストゾーンと証明書は常駐層 global/dev）"
  type        = string
  default     = "dev.chinnhouhou.com"
}

variable "waf_rate_limit" {
  description = "WAF の 1 IP あたり 5 分間のレート制限値（Step 7 の負荷試験では引き上げる）"
  type        = number
  default     = 1000
}

variable "slack_workspace_id" {
  description = "Slack Workspace ID（T0XXXXXXX）。空なら Slack 連携を作らない。値は Git 管理外の terraform.tfvars に書く"
  type        = string
  default     = ""
}

variable "slack_channel_id" {
  description = "Slack Channel ID（C0XXXXXXX）。空なら Slack 連携を作らない"
  type        = string
  default     = ""
}

variable "fis_disrupt_az_index" {
  description = "Step 7 実験 3 で分断する AZ（0 = apne1-az1、1 = apne1-az4）"
  type        = number
  default     = 0
}
