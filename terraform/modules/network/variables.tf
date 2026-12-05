variable "prefix" {
  description = "命名前缀，比如 pf"
  type        = string
}

variable "env" {
  description = "环境名：dev 或 prod"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC 的地址段，必须是 /16（子网按 /24 切）"
  type        = string

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0)) && endswith(var.vpc_cidr, "/16")
    error_message = "vpc_cidr 要写成 /16，比如 10.10.0.0/16。"
  }
}

variable "az_ids" {
  description = "用哪两个 AZ，写 AZ ID（不是 1a/1c 这种名字）"
  type        = list(string)

  validation {
    condition     = length(var.az_ids) == 2 && !contains(var.az_ids, "apne1-az3")
    error_message = "az_ids 要正好 2 个，且不能用 apne1-az3（CloudFront VPC origin 不支持）。"
  }
}

variable "nat_gateway_count" {
  description = "NAT 网关几台：1 = 两个 AZ 共用（省钱），2 = 每个 AZ 一台（高可用）"
  type        = number
  default     = 1

  validation {
    condition     = contains([1, 2], var.nat_gateway_count)
    error_message = "nat_gateway_count 只能是 1 或 2。"
  }
}

variable "flow_log_retention_days" {
  description = "Flow Logs 在 S3 里保留几天"
  type        = number
  default     = 7
}

variable "flow_log_force_destroy" {
  description = "destroy 时桶里有日志也照样删除。dev 用 true，prod 用 false"
  type        = bool
  default     = false
}
