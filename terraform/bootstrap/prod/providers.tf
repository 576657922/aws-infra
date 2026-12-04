provider "aws" {
  region  = "ap-northeast-1"
  profile = var.aws_profile

  # 防手滑：profile 配错时直接报错，不会把 prod 的资源建到别的账号
  allowed_account_ids = [var.account_id]

  default_tags {
    tags = {
      Project   = var.prefix
      Env       = "prod"
      ManagedBy = "terraform"
      Layer     = "bootstrap"
    }
  }
}
