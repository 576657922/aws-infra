# 実験テンプレート 3 つ。テンプレート自体は無料で、start-experiment したときだけ実際に動く。

# 実験 1: サービスのタスクを 1 つランダムに停止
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
    description = "タスクを 1 つ止め、ECS が何秒で補充するかを見る"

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

# 実験 2: RDS の強制フェイルオーバー（Multi-AZ のときだけ有効。シングル AZ では API エラーで実験が失敗する）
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
    description = "プライマリを再起動し、別 AZ のスタンバイへ強制的に切り替える"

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

# 実験 3: 1 つの AZ の private-app サブネットを分断（scope=all: 送受信とも拒否。ただし同じサブネット内の通信は通る）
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
    description = "対象サブネットに全拒否の NACL を一時的に付け、時間が来たら自動で戻す"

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
