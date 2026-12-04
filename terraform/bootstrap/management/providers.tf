# Budgets 和 Cost Explorer（异常检测）的 API 都在 us-east-1
provider "aws" {
  region              = "us-east-1"
  profile             = var.aws_profile
  allowed_account_ids = [var.account_id]

  default_tags {
    tags = {
      Project   = var.prefix
      Env       = "management"
      ManagedBy = "terraform"
      Layer     = "bootstrap"
    }
  }
}
