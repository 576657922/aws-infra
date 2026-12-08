# ==============================================================================
# IAM 两个角色严格分开（面试高频必考）：
#   1. 任务执行角色（Execution Role）：ECS 平台自己用——拉镜像、取 DB 密码、写日志
#   2. 任务角色（Task Role）：容器里跑的程序用——业务访问 AWS + ECS Exec 的 ssmmessages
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

# ---------- 1. 任务执行角色（ECS 平台启动容器用） ----------
resource "aws_iam_role" "execution" {
  name               = "${local.name}-ecs-exec"
  assume_role_policy = data.aws_iam_policy_document.ecs_task_assume.json

  tags = { Name = "${local.name}-ecs-exec" }
}

# AWS 官方托管策略：允许从 ECR 拉镜像、往 CloudWatch Logs 写日志
resource "aws_iam_role_policy_attachment" "execution_managed" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# 最小权限补充：只允许读取当前环境 RDS 对应的那一条 Secrets Manager 密钥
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

# ---------- 2. 任务角色（容器内部进程使用） ----------
resource "aws_iam_role" "task" {
  name               = "${local.name}-ecs-task"
  assume_role_policy = data.aws_iam_policy_document.ecs_task_assume.json

  tags = { Name = "${local.name}-ecs-task" }
}

# ECS Exec 必需的 ssmmessages 权限：挂在任务角色上，挂错到执行角色会进不去容器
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
