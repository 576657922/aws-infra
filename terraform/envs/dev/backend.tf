# env 层的 state 放在 dev 账号自己的桶里（Step 0 建好的），
# 和 bootstrap 用不同的 key，互不影响。
# 这里不写 profile：本地用 AWS_PROFILE=dev 指定账号，
# 以后 GitHub Actions 用 OIDC 拿凭证，同一份代码两边都能跑。
terraform {
  backend "s3" {
    bucket       = "pf-dev-tfstate-663442447240"
    key          = "envs/dev/terraform.tfstate"
    region       = "ap-northeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
