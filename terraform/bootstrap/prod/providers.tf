provider "aws" {
  region  = "ap-northeast-1"
  profile = var.aws_profile

  # 誤操作防止: profile を間違えたらエラーにし、prod のリソースを別アカウントに作らない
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
