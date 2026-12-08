# global 常驻层：放 ECR（以及 Step 4 的托管区、ACM），
# 和 envs/dev 用不同的 state key，平时 destroy envs/dev 不会动到这里。
terraform {
  backend "s3" {
    bucket       = "pf-dev-tfstate-663442447240"
    key          = "global/dev/terraform.tfstate"
    region       = "ap-northeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
