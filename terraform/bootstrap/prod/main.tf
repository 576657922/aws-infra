module "bootstrap" {
  source = "../../modules/account-bootstrap"

  prefix            = var.prefix
  env               = "prod"
  github_repository = var.github_repository

  plan_subjects = ["pull_request", "ref:refs/heads/main"]

  # prod の apply は GitHub Environment "prod" からだけ許可（リポジトリ設定で Required reviewers = 自分）
  apply_subjects = ["environment:prod"]
}
