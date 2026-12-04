module "bootstrap" {
  source = "../../modules/account-bootstrap"

  prefix            = var.prefix
  env               = "prod"
  github_repository = var.github_repository

  plan_subjects = ["pull_request", "ref:refs/heads/main"]

  # prod 的 apply 只认 GitHub Environment "prod"（在仓库设置里配 Required reviewers = 自己）
  apply_subjects = ["environment:prod"]
}
