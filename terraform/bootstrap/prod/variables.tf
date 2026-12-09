variable "prefix" {
  type = string
}

variable "aws_profile" {
  type    = string
  default = "prod"
}

variable "account_id" {
  type = string
}

# GitHub Actions の Immutable OIDC Subject（owner@owner_id/repo@repo_id）に対応。
# リポジトリ名変更や削除後の乗っ取り（Repo-jacking）を防ぐため数字 ID まで固定する。
variable "github_repository" {
  type    = string
  default = "576657922@131113404/aws-infra@1480461783"
}
