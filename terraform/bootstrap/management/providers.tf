# Budgets と Cost Explorer（異常検知）の API は us-east-1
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
