# bootstrap の初回 apply はローカル state。バケット作成後に terraform init -migrate-state で移行した。
# backend には変数を使えないため、バケット名を直接書く。
terraform {
  backend "s3" {
    bucket       = "pf-prod-tfstate-016698545429"
    key          = "bootstrap/prod/terraform.tfstate"
    region       = "ap-northeast-1"
    profile      = "prod"
    encrypt      = true
    use_lockfile = true
  }
}
