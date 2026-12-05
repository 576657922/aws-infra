variable "prefix" {
  description = "命名前缀，比如 pf"
  type        = string
}

variable "env" {
  description = "环境名：dev 或 prod"
  type        = string
}

variable "vpc_id" {
  description = "数据库安全组建在哪个 VPC"
  type        = string
}

variable "db_subnet_ids" {
  description = "isolated-db 层的子网，至少两个 AZ"
  type        = list(string)

  validation {
    condition     = length(var.db_subnet_ids) >= 2
    error_message = "DB 子网组至少要两个 AZ 的子网。"
  }
}

# key 是自己起的名字（比如 ecs），value 是安全组 ID。
# 用 map 不用 list：安全组和数据库同一次 apply 新建时，ID 还不知道，
# 但 key 是写死的，for_each 才能在 plan 阶段算出要建几条规则。
variable "allowed_security_groups" {
  description = "允许连 5432 的来源安全组。Step 2 还没有 ECS，先传空 map"
  type        = map(string)
  default     = {}
}

variable "engine_version" {
  description = "PostgreSQL 版本。只写大版本，小版本由 RDS 自动升级"
  type        = string
  default     = "17"
}

variable "instance_class" {
  description = "实例规格。t4g 是 Graviton（ARM），同级别里最便宜"
  type        = string
  default     = "db.t4g.micro"
}

variable "allocated_storage" {
  description = "硬盘大小（GB）"
  type        = number
  default     = 20
}

variable "db_name" {
  description = "建库时顺便建的数据库名"
  type        = string
  default     = "app"
}

variable "master_username" {
  description = "主用户名。密码不在这里，由 RDS 生成并放进 Secrets Manager"
  type        = string
  default     = "dbadmin"
}

variable "multi_az" {
  description = "true = 另一个 AZ 放同步备库（prod），false = 单台（dev）"
  type        = bool
  default     = false
}

variable "kms_key_id" {
  description = "硬盘加密用的 KMS 钥匙 ARN。null = 用 AWS 托管的 aws/rds（dev）"
  type        = string
  default     = null
}

variable "backup_retention_days" {
  description = "RDS 自动备份保留几天，这几天内可以 PITR"
  type        = number
  default     = 7
}

variable "deletion_protection" {
  description = "删除保护。prod 用 true"
  type        = bool
  default     = true
}

variable "skip_final_snapshot" {
  description = "删库时不留最后快照。dev 用 true，不然每天 destroy 都剩一份快照"
  type        = bool
  default     = false
}

variable "apply_immediately" {
  description = "改配置马上生效（dev），还是等维护窗口（prod）"
  type        = bool
  default     = false
}

variable "enable_aws_backup" {
  description = "用 AWS Backup 另做每日备份计划。dev 默认关，prod 开"
  type        = bool
  default     = false
}

variable "aws_backup_retention_days" {
  description = "AWS Backup 的每日备份留几天"
  type        = number
  default     = 7
}
