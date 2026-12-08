provider "aws" {
  region = "ap-northeast-1"

  # 防手滑：凭证不是 dev 账号就直接报错
  allowed_account_ids = [var.account_id]

  default_tags {
    tags = {
      Project   = var.prefix
      Env       = "dev"
      ManagedBy = "terraform"
      Layer     = "global"
    }
  }
}
