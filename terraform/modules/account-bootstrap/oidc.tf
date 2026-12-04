# GitHub Actions OIDC Provider。AWS 现在自己校验 GitHub 的证书，thumbprint 不再需要手填。
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

locals {
  plan_subs  = [for s in var.plan_subjects : "repo:${var.github_repository}:${s}"]
  apply_subs = [for s in var.apply_subjects : "repo:${var.github_repository}:${s}"]
}

data "aws_iam_policy_document" "plan_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    # 用 StringEquals 精确匹配，不用通配符，避免放进别的分支或 fork
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.plan_subs
    }
  }
}

data "aws_iam_policy_document" "apply_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.apply_subs
    }
  }
}

# ---------- plan 角色：只读 + 只能动 .tflock ----------
resource "aws_iam_role" "plan" {
  name                 = "${var.prefix}-${var.env}-gha-plan"
  assume_role_policy   = data.aws_iam_policy_document.plan_trust.json
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "plan_readonly" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

data "aws_iam_policy_document" "plan_state" {
  statement {
    sid       = "ListStateBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }
  statement {
    sid       = "ReadStateOnly"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.state.arn}/*.tfstate"]
  }
  statement {
    sid       = "LockFileOnly"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.state.arn}/*.tflock"]
  }
}

resource "aws_iam_role_policy" "plan_state" {
  name   = "terraform-state-plan"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.plan_state.json
}

# ---------- apply 角色 ----------
resource "aws_iam_role" "apply" {
  name                 = "${var.prefix}-${var.env}-gha-apply"
  assume_role_policy   = data.aws_iam_policy_document.apply_trust.json
  max_session_duration = 3600
}

# 【猜测】apply 先挂 AdministratorAccess：env 层要建 VPC/ECS/RDS/CloudFront/WAF/IAM/FIS，
# 一开始就收窄会频繁卡权限。靠信任策略（只认 GitHub Environment）+ prod 手动批准来兜底，
# 第二阶段再加 permissions boundary 或改成自定义策略。面试时可以把这个取舍写进 ADR。
resource "aws_iam_role_policy_attachment" "apply_admin" {
  role       = aws_iam_role.apply.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}
