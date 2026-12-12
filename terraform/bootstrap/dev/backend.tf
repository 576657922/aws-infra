# bootstrap の初回 apply はローカル state。バケット作成後に terraform init -migrate-state で移行した。
# backend には変数を使えないため、バケット名を直接書く。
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
