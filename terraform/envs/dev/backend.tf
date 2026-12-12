# envs 層の state は dev アカウント自身のバケット（Step 0 で作成）に置く。
# bootstrap とは key を分けて互いに影響しないようにする。
# ここに profile は書かない。ローカルでは AWS_PROFILE=dev で指定し、
# GitHub Actions では OIDC で認証する。同じコードがどちらでも動く。
terraform {
  backend "s3" {
    bucket       = "pf-dev-tfstate-663442447240"
    key          = "envs/dev/terraform.tfstate"
    region       = "ap-northeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
