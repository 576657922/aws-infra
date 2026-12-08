# ==============================================================================
# 安全组链（一层只认前一层）：
#   (Step 4 CloudFront) → sg-alb(:80) → sg-task(:8080) → sg-db(:5432)
# ==============================================================================

# ---------- ALB 安全组 ----------
resource "aws_security_group" "alb" {
  name        = "${local.name}-alb"
  description = "Internal ALB for ECS service"
  vpc_id      = var.vpc_id

  tags = { Name = "${local.name}-alb" }
}

# Step 4 接入 CloudFront 后，只放行 CloudFront VPC Origin 的安全组
resource "aws_vpc_security_group_ingress_rule" "alb_from_allowed" {
  for_each = var.alb_allowed_security_groups

  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  description                  = "HTTP from ${each.key}"

  tags = { Name = "${local.name}-alb-from-${each.key}" }
}

# Step 3 验收用：允许通过 ECS Exec 从容器内部 curl internal ALB
resource "aws_vpc_security_group_ingress_rule" "alb_from_ecs" {
  count = var.allow_ecs_to_alb ? 1 : 0

  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.task.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  description                  = "HTTP from ECS tasks for internal verification"

  tags = { Name = "${local.name}-alb-from-ecs" }
}

# ALB 出站：只放行到 ECS 任务安全组的应用端口
resource "aws_vpc_security_group_egress_rule" "alb_to_task" {
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.task.id
  ip_protocol                  = "tcp"
  from_port                    = var.container_port
  to_port                      = var.container_port
  description                  = "Forward traffic to ECS tasks"

  tags = { Name = "${local.name}-alb-to-task" }
}

# ---------- ECS 任务安全组 ----------
resource "aws_security_group" "task" {
  name        = "${local.name}-ecs-task"
  description = "ECS Fargate tasks, ingress from internal ALB only"
  vpc_id      = var.vpc_id

  tags = { Name = "${local.name}-ecs-task" }
}

# 任务入站：只认 ALB 安全组发来的应用端口，不放行其他任何来源（也不开 22 端口）
resource "aws_vpc_security_group_ingress_rule" "task_from_alb" {
  security_group_id            = aws_security_group.task.id
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = var.container_port
  to_port                      = var.container_port
  description                  = "App port from internal ALB only"

  tags = { Name = "${local.name}-task-from-alb" }
}

# 任务出站 1：连 RDS PostgreSQL（只放行到 DB 安全组的 5432）
resource "aws_vpc_security_group_egress_rule" "task_to_db" {
  security_group_id            = aws_security_group.task.id
  referenced_security_group_id = var.db_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = var.db_port
  to_port                      = var.db_port
  description                  = "PostgreSQL to RDS security group"

  tags = { Name = "${local.name}-task-to-db" }
}

# 任务出站 2：443 HTTPS 出站（拉 ECR 镜像、取 Secrets Manager、写 Logs、连 SSM 中转）
# trivy:ignore:AVD-AWS-0104 走 NAT 访问 AWS 托管 API（ECR/Secrets Manager/Logs/SSM）需开放 443 出站；见 ADR 0003
resource "aws_vpc_security_group_egress_rule" "task_https_out" {
  security_group_id = aws_security_group.task.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  description       = "HTTPS outbound to AWS APIs (ECR, Secrets Manager, Logs, SSM)"

  tags = { Name = "${local.name}-task-https-out" }
}

# 任务出站 3：VPC 内部 DNS 解析（10.x.0.2:53），没开的话域名全解析不了
resource "aws_vpc_security_group_egress_rule" "task_dns_udp" {
  security_group_id = aws_security_group.task.id
  cidr_ipv4         = var.vpc_cidr
  ip_protocol       = "udp"
  from_port         = 53
  to_port           = 53
  description       = "DNS UDP to VPC resolver"

  tags = { Name = "${local.name}-task-dns-udp" }
}

resource "aws_vpc_security_group_egress_rule" "task_dns_tcp" {
  security_group_id = aws_security_group.task.id
  cidr_ipv4         = var.vpc_cidr
  ip_protocol       = "tcp"
  from_port         = 53
  to_port           = 53
  description       = "DNS TCP to VPC resolver"

  tags = { Name = "${local.name}-task-dns-tcp" }
}

# 任务出站 4（Step 3 验收开关）：从容器内部 curl internal ALB 80 端口
resource "aws_vpc_security_group_egress_rule" "task_to_alb" {
  count = var.allow_ecs_to_alb ? 1 : 0

  security_group_id            = aws_security_group.task.id
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  description                  = "HTTP to internal ALB for Step 3 verification"

  tags = { Name = "${local.name}-task-to-alb" }
}

# ==============================================================================
# internal ALB（放在 private-app 子网，没有公网 IP，外网直连不了）
# ==============================================================================

resource "aws_lb" "this" {
  name                       = "${local.name}-alb"
  internal                   = true
  load_balancer_type         = "application"
  subnets                    = var.app_subnet_ids
  security_groups            = [aws_security_group.alb.id]
  drop_invalid_header_fields = true

  tags = { Name = "${local.name}-alb" }
}

resource "aws_lb_target_group" "app" {
  name                 = "${local.name}-app-tg"
  port                 = var.container_port
  protocol             = "HTTP"
  vpc_id               = var.vpc_id
  target_type          = "ip" # Fargate awsvpc 模式必须用 ip
  deregistration_delay = 30

  health_check {
    path                = "/health"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = { Name = "${local.name}-app-tg" }
}

# trivy:ignore:AVD-AWS-0054 internal ALB 仅在 VPC 内网可达，外网 TLS 在 Step 4 CloudFront 终结
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }

  tags = { Name = "${local.name}-alb-http" }
}
