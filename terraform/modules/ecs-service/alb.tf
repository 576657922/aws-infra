# ==============================================================================
# SG の連鎖（各層は 1 つ前の層からだけ受け付ける）:
#   (Step 4 CloudFront) → sg-alb(:80) → sg-task(:8080) → sg-db(:5432)
# ==============================================================================

# ---------- ALB の SG ----------
resource "aws_security_group" "alb" {
  name        = "${local.name}-alb"
  description = "Internal ALB for ECS service"
  vpc_id      = var.vpc_id

  tags = { Name = "${local.name}-alb" }
}

# Step 4 で CloudFront に接続した後は、CloudFront VPC origin の SG だけを許可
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

# Step 3 の検証用: ECS Exec でコンテナ内から internal ALB に curl できるようにする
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

# ALB の送信: ECS タスクの SG のアプリポートだけ
resource "aws_vpc_security_group_egress_rule" "alb_to_task" {
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.task.id
  ip_protocol                  = "tcp"
  from_port                    = var.container_port
  to_port                      = var.container_port
  description                  = "Forward traffic to ECS tasks"

  tags = { Name = "${local.name}-alb-to-task" }
}

# ---------- ECS タスクの SG ----------
resource "aws_security_group" "task" {
  name        = "${local.name}-ecs-task"
  description = "ECS Fargate tasks, ingress from internal ALB only"
  vpc_id      = var.vpc_id

  tags = { Name = "${local.name}-ecs-task" }
}

# タスクの受信: ALB の SG からのアプリポートだけ。ほかは一切許可しない（22 番も開けない）
resource "aws_vpc_security_group_ingress_rule" "task_from_alb" {
  security_group_id            = aws_security_group.task.id
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = var.container_port
  to_port                      = var.container_port
  description                  = "App port from internal ALB only"

  tags = { Name = "${local.name}-task-from-alb" }
}

# タスクの送信 1: RDS PostgreSQL（DB の SG の 5432 だけ）
resource "aws_vpc_security_group_egress_rule" "task_to_db" {
  security_group_id            = aws_security_group.task.id
  referenced_security_group_id = var.db_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = var.db_port
  to_port                      = var.db_port
  description                  = "PostgreSQL to RDS security group"

  tags = { Name = "${local.name}-task-to-db" }
}

# タスクの送信 2: 443（ECR からの pull、Secrets Manager、Logs、ECS Exec の SSM）
# trivy:ignore:AVD-AWS-0104 NAT 経由で AWS API（ECR / Secrets Manager / Logs / SSM）に出るため 443 の送信が必要。ADR-0003 参照
resource "aws_vpc_security_group_egress_rule" "task_https_out" {
  security_group_id = aws_security_group.task.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  description       = "HTTPS outbound to AWS APIs (ECR, Secrets Manager, Logs, SSM)"

  tags = { Name = "${local.name}-task-https-out" }
}

# タスクの送信 3: VPC 内 DNS（10.x.0.2:53）。開けないと名前解決ができない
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

# タスクの送信 4（Step 3 の検証用スイッチ）: コンテナ内から internal ALB の 80 番へ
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
# internal ALB（private-app サブネットに置く。パブリック IP がなく、外から直接届かない）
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
  target_type          = "ip" # Fargate（awsvpc）では ip が必須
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

# trivy:ignore:AVD-AWS-0054 internal ALB は VPC 内からしか届かない。外部向け TLS は CloudFront で終端（Step 4）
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
