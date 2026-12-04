# bootstrap 第一次 apply 用的是本地 state，桶建好后用 terraform init -migrate-state 迁进来。
# backend 里不能用变量，所以桶名直接写死。
terraform {
  backend "s3" {
    bucket       = "pf-dev-tfstate-663442447240"
    key          = "bootstrap/dev/terraform.tfstate"
    region       = "ap-northeast-1"
    profile      = "dev"
    encrypt      = true
    use_lockfile = true
  }
}
