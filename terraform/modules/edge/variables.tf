variable "prefix" {
  description = "命名前缀"
  type        = string
}

variable "env" {
  description = "环境名（dev / prod）"
  type        = string
}

variable "vpc_id" {
  description = "目标 VPC ID（按 group-name + vpc-id 精确查找 CloudFront-VPCOrigins-Service-SG）"
  type        = string
}

variable "alb_arn" {
  description = "东京区域 internal ALB 的 ARN"
  type        = string
}

variable "alb_dns_name" {
  description = "东京区域 internal ALB 的内网域名"
  type        = string
}

variable "alb_security_group_id" {
  description = "internal ALB 的安全组 ID（将向其添加仅允许 CloudFront VPC Origin 的 80 入站规则）"
  type        = string
}

variable "domain_name" {
  description = "对外访问域名（例如 dev.chinnhouhou.com）"
  type        = string
}

variable "hosted_zone_id" {
  description = "Route 53 托管区 ID（来自 global 常驻层）"
  type        = string
}

variable "acm_certificate_arn" {
  description = "us-east-1 已签发的 ACM 证书 ARN（来自 global 常驻层）"
  type        = string
}

variable "waf_rate_limit" {
  description = "WAF 单 IP 每 5 分钟限速阈值（Step 7 压测时可按需调高）"
  type        = number
  default     = 1000
}

variable "waf_log_retention_days" {
  description = "us-east-1 WAF CloudWatch 日志保留天数"
  type        = number
  default     = 7
}
