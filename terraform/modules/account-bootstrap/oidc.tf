# GitHub Actions の OIDC プロバイダー。現在は AWS が GitHub の証明書を自前で検証するため、thumbprint の手入力は不要。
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
    # ワイルドカードではなく StringEquals で完全一致させ、他のブランチや fork を通さない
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

# ---------- plan ロール: 読み取り + .tflock の操作のみ ----------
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

# ---------- apply ロール ----------
resource "aws_iam_role" "apply" {
  name                 = "${var.prefix}-${var.env}-gha-apply"
  assume_role_policy   = data.aws_iam_policy_document.apply_trust.json
  max_session_duration = 3600
}

# 【推測】apply には当面 AdministratorAccess を付ける。envs 層で VPC / ECS / RDS / CloudFront / WAF / IAM / FIS を作るため、
# 最初から絞ると権限不足で頻繁に止まる。信頼ポリシー（GitHub Environment のみ許可）と prod の手動承認で補い、
# 第 2 フェーズで permissions boundary かカスタムポリシーに絞る。
resource "aws_iam_role_policy_attachment" "apply_admin" {
  role       = aws_iam_role.apply.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}
