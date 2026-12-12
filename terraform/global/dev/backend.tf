# global 常駐層: ECR（と Step 4 のホストゾーン・ACM）を置く。
# envs/dev とは state key を分けているので、envs/dev を destroy してもここは消えない。
terraform {
  backend "s3" {
    bucket       = "pf-dev-tfstate-663442447240"
    key          = "global/dev/terraform.tfstate"
    region       = "ap-northeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
