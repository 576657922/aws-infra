module "bootstrap" {
  source = "../../modules/account-bootstrap"

  prefix            = var.prefix
  env               = "dev"
  github_repository = var.github_repository

  # plan: PR（sub = pull_request）と main への push で実行
  plan_subjects = ["pull_request", "ref:refs/heads/main"]

  # 【推測】dev の apply は GitHub Environment "dev" からだけ許可する。
  # 注意: job に environment: を書くと、トークンの sub は ref:... ではなく environment:<名前> になる
  apply_subjects = ["environment:dev"]
}
