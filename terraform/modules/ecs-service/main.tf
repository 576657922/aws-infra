locals {
  name = "${var.prefix}-${var.env}"
}

# 1. 容器日志组：设 7 天自动过期，防止日志无限累积收费
resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/${local.name}-app"
  retention_in_days = var.log_retention_days

  tags = { Name = "/ecs/${local.name}-app" }
}

# 2. ECS 集群：开启 Container Insights，Step 6 用来监控 RunningTaskCount < DesiredTaskCount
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

# 3. 任务定义：规定镜像、CPU/内存、ARM64 架构、双角色、以及启动时从 Secrets Manager 注入密码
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

      # ECS Exec 推荐打开 initProcessEnabled，回收子进程防止僵尸进程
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

      # 直接从 RDS 托管的 Secrets Manager JSON 里提取 username 和 password，不经过代码和 tfstate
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

# 4. ECS 服务：维持跨 2 AZ 的任务数、挂 internal ALB、开熔断自动回滚和 ECS Exec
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

  # 防止后续 terraform apply 把 CI 新发布的版本或 Auto Scaling 扩容后的数量打回原样
  lifecycle {
    ignore_changes = [task_definition, desired_count]
  }

  depends_on = [aws_lb_listener.http]

  tags = { Name = "${local.name}-app" }
}
