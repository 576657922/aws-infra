variable "prefix" {
  description = "命名の接頭辞（例: pf）"
  type        = string
}

variable "env" {
  description = "環境名: dev または prod"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC の CIDR。/16 で指定する（サブネットは /24 で切る）"
  type        = string

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0)) && endswith(var.vpc_cidr, "/16")
    error_message = "vpc_cidr は /16 で指定してください（例: 10.10.0.0/16）。"
  }
}

variable "az_ids" {
  description = "使う 2 つの AZ。AZ 名（1a / 1c）ではなく AZ ID で指定する"
  type        = list(string)

  validation {
    condition     = length(var.az_ids) == 2 && !contains(var.az_ids, "apne1-az3")
    error_message = "az_ids はちょうど 2 つ、かつ apne1-az3 は不可（CloudFront VPC origins 非対応）。"
  }
}

variable "nat_gateway_count" {
  description = "NAT Gateway の台数: 1 = 2 AZ で共用（低コスト）、2 = AZ ごとに 1 台（高可用）"
  type        = number
  default     = 1

  validation {
    condition     = contains([1, 2], var.nat_gateway_count)
    error_message = "nat_gateway_count は 1 か 2 のみ指定できます。"
  }
}

variable "flow_log_retention_days" {
  description = "Flow Logs を S3 に保存する日数"
  type        = number
  default     = 7
}

variable "flow_log_force_destroy" {
  description = "destroy 時にログが残っていてもバケットを削除する。dev は true、prod は false"
  type        = bool
  default     = false
}
