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

# CloudFront 的 ACM 证书必须建在 us-east-1（美东弗吉尼亚）
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"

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
