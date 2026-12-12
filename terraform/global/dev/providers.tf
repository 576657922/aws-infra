provider "aws" {
  region = "ap-northeast-1"

  # 誤操作防止: 認証情報が dev アカウントでなければエラーにする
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

# CloudFront 用の ACM 証明書は us-east-1（バージニア北部）に作る必要がある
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
