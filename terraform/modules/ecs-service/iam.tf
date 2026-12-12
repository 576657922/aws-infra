# ==============================================================================
# IAM ロールは 2 つに分ける:
#   1. タスク実行ロール（Execution Role）: ECS 基盤が使う。イメージの pull、DB パスワードの取得、ログ出力
#   2. タスクロール（Task Role）: コンテナ内のアプリが使う。AWS への業務アクセスと ECS Exec の ssmmessages
# ==============================================================================

data "aws_iam_policy_document" "ecs_task_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

# ---------- 1. タスク実行ロール（ECS 基盤がコンテナを起動するときに使う） ----------
resource "aws_iam_role" "execution" {
  name               = "${local.name}-ecs-exec"
  assume_role_policy = data.aws_iam_policy_document.ecs_task_assume.json

  tags = { Name = "${local.name}-ecs-exec" }
}

# AWS 管理ポリシー: ECR からの pull と CloudWatch Logs への書き込み
resource "aws_iam_role_policy_attachment" "execution_managed" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# 最小権限の追加: この環境の RDS 用シークレット 1 つだけを読める
data "aws_iam_policy_document" "execution_secrets" {
  statement {
    sid       = "ReadDbMasterSecret"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [var.db_secret_arn]
  }

  dynamic "statement" {
    for_each = var.db_kms_key_arn != null ? [var.db_kms_key_arn] : []
    content {
      sid       = "DecryptSecretWithCmk"
      actions   = ["kms:Decrypt"]
      resources = [statement.value]
    }
  }
}

resource "aws_iam_role_policy" "execution_secrets" {
  name   = "read-db-secret"
  role   = aws_iam_role.execution.id
  policy = data.aws_iam_policy_document.execution_secrets.json
}

# ---------- 2. タスクロール（コンテナ内のプロセスが使う） ----------
resource "aws_iam_role" "task" {
  name               = "${local.name}-ecs-task"
  assume_role_policy = data.aws_iam_policy_document.ecs_task_assume.json

  tags = { Name = "${local.name}-ecs-task" }
}

# ECS Exec に必要な ssmmessages 権限はタスクロールに付ける。実行ロールに付けてもコンテナに入れない
data "aws_iam_policy_document" "task_ecs_exec" {
  statement {
    sid = "AllowEcsExecChannels"
    actions = [
      "ssmmessages:CreateControlChannel",
      "ssmmessages:CreateDataChannel",
      "ssmmessages:OpenControlChannel",
      "ssmmessages:OpenDataChannel",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "task_ecs_exec" {
  name   = "ecs-exec-ssm"
  role   = aws_iam_role.task.id
  policy = data.aws_iam_policy_document.task_ecs_exec.json
}
