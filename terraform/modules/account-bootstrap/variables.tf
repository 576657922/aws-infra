variable "prefix" {
  description = "リソース命名の接頭辞（例: pf）"
  type        = string
}

variable "env" {
  description = "環境名: dev / prod"
  type        = string
}

variable "github_repository" {
  description = "<owner>/<repo>。OIDC の信頼ポリシーで使う"
  type        = string
}

variable "plan_subjects" {
  description = "plan ロールに許可する OIDC sub の後半（repo:<owner>/<repo>: の後ろにつなげる）"
  type        = list(string)
}

variable "apply_subjects" {
  description = "apply ロールに許可する OIDC sub の後半（repo:<owner>/<repo>: の後ろにつなげる）"
  type        = list(string)
}

variable "noncurrent_version_expiration_days" {
  description = "state の旧バージョンの保持日数"
  type        = number
  default     = 90 # 【推測】90 日あればロールバックに足り、溜まりすぎない
}
