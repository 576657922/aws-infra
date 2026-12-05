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
