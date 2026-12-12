variable "prefix" {
  description = "命名の接頭辞"
  type        = string
}

variable "env" {
  description = "環境名（dev / prod）"
  type        = string
}

variable "vpc_id" {
  description = "対象の VPC ID（group-name と vpc-id で CloudFront-VPCOrigins-Service-SG を特定する）"
  type        = string
}

variable "alb_arn" {
  description = "東京リージョンの internal ALB の ARN"
  type        = string
}

variable "alb_dns_name" {
  description = "東京リージョンの internal ALB の DNS 名"
  type        = string
}

variable "alb_security_group_id" {
  description = "internal ALB の SG ID（CloudFront VPC origin からの 80 番だけを許可するルールを追加する）"
  type        = string
}

variable "domain_name" {
  description = "公開ドメイン（例: dev.chinnhouhou.com）"
  type        = string
}

variable "hosted_zone_id" {
  description = "Route 53 ホストゾーン ID（常駐層 global から）"
  type        = string
}

variable "acm_certificate_arn" {
  description = "us-east-1 で発行済みの ACM 証明書 ARN（常駐層 global から）"
  type        = string
}

variable "waf_rate_limit" {
  description = "WAF の 1 IP あたり 5 分間のレート制限値（Step 7 の負荷試験では引き上げる）"
  type        = number
  default     = 1000
}

variable "waf_log_retention_days" {
  description = "us-east-1 の WAF ログ（CloudWatch Logs）の保持日数"
  type        = number
  default     = 7
}
