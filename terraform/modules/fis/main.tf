# 三个实验模板。模板本身不花钱，只有 start-experiment 时才真的动手。

# 实验 1：随机停掉服务里的 1 个任务
resource "aws_fis_experiment_template" "ecs_stop_task" {
  description = "${local.name}: stop 1 ECS task"
  role_arn    = aws_iam_role.fis.arn

  stop_condition {
    source = "aws:cloudwatch:alarm"
    value  = aws_cloudwatch_metric_alarm.stop.arn
  }

  action {
    name        = "stop-one-task"
    action_id   = "aws:ecs:stop-task"
    description = "停 1 个任务，看 ECS 多久补回来"

    target {
      key   = "Tasks"
      value = "app-tasks"
    }
  }

  target {
    name           = "app-tasks"
    resource_type  = "aws:ecs:task"
    selection_mode = "COUNT(1)"
    parameters = {
      cluster = var.ecs_cluster_name
      service = var.ecs_service_name
    }
  }

  tags = { Name = "${local.name}-fis-ecs-stop-task" }
}

# 实验 2：RDS 强制切主（只对 Multi-AZ 有效；单 AZ 时 API 直接报错，实验失败）
resource "aws_fis_experiment_template" "rds_failover" {
  description = "${local.name}: RDS Multi-AZ forced failover"
  role_arn    = aws_iam_role.fis.arn

  stop_condition {
    source = "aws:cloudwatch:alarm"
    value  = aws_cloudwatch_metric_alarm.stop.arn
  }

  action {
    name        = "force-failover"
    action_id   = "aws:rds:reboot-db-instances"
    description = "重启主库并强制切到另一个 AZ 的备库"

    parameter {
      key   = "forceFailover"
      value = "true"
    }

    target {
      key   = "DBInstances"
      value = "db"
    }
  }

  target {
    name           = "db"
    resource_type  = "aws:rds:db"
    selection_mode = "ALL"
    resource_arns  = [local.db_arn]
  }

  tags = { Name = "${local.name}-fis-rds-failover" }
}

# 实验 3：一个 AZ 的 private-app 子网断网（scope=all：进出都拒，但同一子网内部照通）
resource "aws_fis_experiment_template" "az_disrupt" {
  description = "${local.name}: disrupt connectivity of 1 AZ (private-app)"
  role_arn    = aws_iam_role.fis.arn

  stop_condition {
    source = "aws:cloudwatch:alarm"
    value  = aws_cloudwatch_metric_alarm.stop.arn
  }

  action {
    name        = "disrupt-app-subnet"
    action_id   = "aws:network:disrupt-connectivity"
    description = "给目标子网临时换上全拒绝的 NACL，到时自动还原"

    parameter {
      key   = "scope"
      value = "all"
    }

    parameter {
      key   = "duration"
      value = var.disrupt_duration
    }

    target {
      key   = "Subnets"
      value = "app-subnet"
    }
  }

  target {
    name           = "app-subnet"
    resource_type  = "aws:ec2:subnet"
    selection_mode = "ALL"
    resource_arns  = [local.disrupt_subnet_arn]
  }

  tags = { Name = "${local.name}-fis-az-disrupt" }
}
