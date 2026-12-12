locals {
  name = "${var.prefix}-${var.env}"
}

# 1. コンテナのロググループ: 7 日で期限切れにし、ログが溜まって課金され続けないようにする
resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/${local.name}-app"
  retention_in_days = var.log_retention_days

  tags = { Name = "/ecs/${local.name}-app" }
}

# 2. ECS クラスター: Container Insights を有効化（Step 6 で RunningTaskCount < DesiredTaskCount の監視に使う）
resource "aws_ecs_cluster" "this" {
  name = "${local.name}-cluster"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }

  tags = { Name = "${local.name}-cluster" }
}

resource "aws_ecs_cluster_capacity_providers" "this" {
  cluster_name       = aws_ecs_cluster.this.name
  capacity_providers = ["FARGATE", "FARGATE_SPOT"]

  default_capacity_provider_strategy {
    capacity_provider = "FARGATE"
    weight            = 1
    base              = 1
  }
}

# 3. タスク定義: イメージ、CPU / メモリ、ARM64、2 つのロール、起動時に Secrets Manager からパスワードを注入
resource "aws_ecs_task_definition" "this" {
  family                   = "${local.name}-app"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = var.cpu
  memory                   = var.memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = var.cpu_architecture
  }

  container_definitions = jsonencode([
    {
      name      = "app"
      image     = "${var.ecr_repository_url}:${var.initial_image_tag}"
      essential = true

      portMappings = [
        {
          containerPort = var.container_port
          hostPort      = var.container_port
          protocol      = "tcp"
        }
      ]

      # ECS Exec では initProcessEnabled が推奨（子プロセスを回収してゾンビプロセスを防ぐ）
      linuxParameters = {
        initProcessEnabled = true
      }

      environment = [
        { name = "APP_ENV", value = var.env },
        { name = "DB_HOST", value = var.db_host },
        { name = "DB_PORT", value = tostring(var.db_port) },
        { name = "DB_NAME", value = var.db_name },
        { name = "FAULT_DB_500", value = tostring(var.fault_db_500) },
      ]

      # RDS 管理の Secrets Manager の JSON から username と password を直接取り出す。コードや tfstate を通らない
      secrets = [
        {
          name      = "DB_USER"
          valueFrom = "${var.db_secret_arn}:username::"
        },
        {
          name      = "DB_PASSWORD"
          valueFrom = "${var.db_secret_arn}:password::"
        }
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.app.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "app"
        }
      }
    }
  ])

  tags = { Name = "${local.name}-app" }
}

# 4. ECS サービス: 2 AZ でタスク数を維持、internal ALB に登録、サーキットブレーカー（自動ロールバック）と ECS Exec を有効化
resource "aws_ecs_service" "this" {
  name                              = "${local.name}-app"
  cluster                           = aws_ecs_cluster.this.id
  task_definition                   = aws_ecs_task_definition.this.arn
  desired_count                     = var.desired_count
  launch_type                       = "FARGATE"
  enable_execute_command            = true
  health_check_grace_period_seconds = 60

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  network_configuration {
    subnets          = var.app_subnet_ids
    security_groups  = [aws_security_group.task.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.app.arn
    container_name   = "app"
    container_port   = var.container_port
  }

  # 後の terraform apply で、CI がデプロイしたバージョンや Auto Scaling 後のタスク数を元に戻さないようにする
  lifecycle {
    ignore_changes = [task_definition, desired_count]
  }

  depends_on = [aws_lb_listener.http]

  tags = { Name = "${local.name}-app" }
}
