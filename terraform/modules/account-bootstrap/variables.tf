variable "prefix" {
  description = "资源命名前缀，如 pf"
  type        = string
}

variable "env" {
  description = "环境名：dev / prod"
  type        = string
}

variable "github_repository" {
  description = "<owner>/<repo>，OIDC 信任策略用"
  type        = string
}

variable "plan_subjects" {
  description = "plan 角色允许的 OIDC sub 后缀（拼在 repo:<owner>/<repo>: 之后）"
  type        = list(string)
}

variable "apply_subjects" {
  description = "apply 角色允许的 OIDC sub 后缀（拼在 repo:<owner>/<repo>: 之后）"
  type        = list(string)
}

variable "noncurrent_version_expiration_days" {
  description = "state 旧版本保留天数"
  type        = number
  default     = 90 # 【猜测】90 天，够回滚也不至于堆积
}
