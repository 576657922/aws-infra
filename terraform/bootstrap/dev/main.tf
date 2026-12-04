module "bootstrap" {
  source = "../../modules/account-bootstrap"

  prefix            = var.prefix
  env               = "dev"
  github_repository = var.github_repository

  # plan：PR 触发（sub = pull_request），以及 main 上的 push 触发
  plan_subjects = ["pull_request", "ref:refs/heads/main"]

  # 【猜测】dev 的 apply 只认 GitHub Environment "dev"。
  # 注意：job 里写了 environment: 之后，token 的 sub 会变成 environment:<名字>，不再是 ref:...
  apply_subjects = ["environment:dev"]
}
