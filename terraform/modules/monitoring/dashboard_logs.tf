# ==============================================================================
# 1. CloudWatch ダッシュボード: リクエスト経路の順に上から並べる（CloudFront → ALB → ECS → RDS）
#    1 つのダッシュボードで複数リージョンを表示できる: 1 行目は us-east-1、残り 3 行は ap-northeast-1。
# ==============================================================================

resource "aws_cloudwatch_dashboard" "overview" {
  dashboard_name = "${local.name}-overview"

  dashboard_body = jsonencode({
    widgets = [
      # Row 1: 入口（CloudFront・us-east-1）
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6
        properties = {
          title  = "1. CloudFront Requests (us-east-1)"
          region = "us-east-1"
          view   = "timeSeries"
          period = 60
          stat   = "Sum"
          metrics = [
            ["AWS/CloudFront", "Requests", "Region", "Global", "DistributionId", var.cloudfront_distribution_id]
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 0
        width  = 12
        height = 6
        properties = {
          title  = "1. CloudFront 4xx / 5xx Error Rate % (us-east-1)"
          region = "us-east-1"
          view   = "timeSeries"
          period = 60
          stat   = "Average"
          metrics = [
            ["AWS/CloudFront", "5xxErrorRate", "Region", "Global", "DistributionId", var.cloudfront_distribution_id],
            ["AWS/CloudFront", "4xxErrorRate", "Region", "Global", "DistributionId", var.cloudfront_distribution_id]
          ]
          annotations = {
            horizontal = [
              { label = "5xx Threshold", value = var.cloudfront_5xx_rate_threshold }
            ]
          }
        }
      },

      # Row 2: ロードバランサ（ALB · ap-northeast-1）
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 8
        height = 6
        properties = {
          title  = "2. ALB 5xx Count (ELB vs Target)"
          region = var.aws_region
          view   = "timeSeries"
          period = 60
          stat   = "Sum"
          metrics = [
            ["AWS/ApplicationELB", "HTTPCode_ELB_5XX_Count", "LoadBalancer", var.alb_arn_suffix],
            ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "LoadBalancer", var.alb_arn_suffix]
          ]
          annotations = {
            horizontal = [
              { label = "5xx Threshold", value = var.alb_5xx_count_threshold }
            ]
          }
        }
      },
      {
        type   = "metric"
        x      = 8
        y      = 6
        width  = 8
        height = 6
        properties = {
          title  = "2. ALB TargetResponseTime (p99 vs Avg, sec)"
          region = var.aws_region
          view   = "timeSeries"
          period = 60
          metrics = [
            ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", var.alb_arn_suffix, { stat = "p99", label = "p99" }],
            ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", var.alb_arn_suffix, { stat = "Average", label = "Average" }]
          ]
          annotations = {
            horizontal = [
              { label = "p99 Threshold", value = var.alb_latency_p99_threshold_seconds }
            ]
          }
        }
      },
      {
        type   = "metric"
        x      = 16
        y      = 6
        width  = 8
        height = 6
        properties = {
          title  = "2. ALB Healthy / UnHealthy Hosts"
          region = var.aws_region
          view   = "timeSeries"
          period = 60
          metrics = [
            ["AWS/ApplicationELB", "HealthyHostCount", "TargetGroup", var.target_group_arn_suffix, "LoadBalancer", var.alb_arn_suffix, { stat = "Minimum" }],
            ["AWS/ApplicationELB", "UnHealthyHostCount", "TargetGroup", var.target_group_arn_suffix, "LoadBalancer", var.alb_arn_suffix, { stat = "Maximum" }]
          ]
        }
      },

      # Row 3: コンテナ（ECS Fargate · ap-northeast-1）
      {
        type   = "metric"
        x      = 0
        y      = 12
        width  = 12
        height = 6
        properties = {
          title  = "3. ECS CPU & Memory Utilization (%)"
          region = var.aws_region
          view   = "timeSeries"
          period = 60
          stat   = "Average"
          metrics = [
            ["AWS/ECS", "CPUUtilization", "ServiceName", var.ecs_service_name, "ClusterName", var.ecs_cluster_name],
            ["AWS/ECS", "MemoryUtilization", "ServiceName", var.ecs_service_name, "ClusterName", var.ecs_cluster_name]
          ]
          annotations = {
            horizontal = [
              { label = "CPU/Mem Threshold", value = var.ecs_cpu_threshold }
            ]
          }
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 12
        width  = 12
        height = 6
        properties = {
          title  = "3. ECS Desired vs Running Task Count (Container Insights)"
          region = var.aws_region
          view   = "timeSeries"
          period = 60
          stat   = "Average"
          metrics = [
            ["ECS/ContainerInsights", "DesiredTaskCount", "ServiceName", var.ecs_service_name, "ClusterName", var.ecs_cluster_name],
            ["ECS/ContainerInsights", "RunningTaskCount", "ServiceName", var.ecs_service_name, "ClusterName", var.ecs_cluster_name]
          ]
        }
      },

      # Row 4: データベース（RDS PostgreSQL · ap-northeast-1）
      {
        type   = "metric"
        x      = 0
        y      = 18
        width  = 8
        height = 6
        properties = {
          title  = "4. RDS CPU Utilization (%)"
          region = var.aws_region
          view   = "timeSeries"
          period = 60
          stat   = "Average"
          metrics = [
            ["AWS/RDS", "CPUUtilization", "DBInstanceIdentifier", var.db_instance_identifier]
          ]
          annotations = {
            horizontal = [
              { label = "CPU Threshold", value = var.rds_cpu_threshold }
            ]
          }
        }
      },
      {
        type   = "metric"
        x      = 8
        y      = 18
        width  = 8
        height = 6
        properties = {
          title  = "4. RDS Database Connections"
          region = var.aws_region
          view   = "timeSeries"
          period = 60
          stat   = "Average"
          metrics = [
            ["AWS/RDS", "DatabaseConnections", "DBInstanceIdentifier", var.db_instance_identifier]
          ]
          annotations = {
            horizontal = [
              { label = "Conn Threshold", value = var.rds_connections_threshold }
            ]
          }
        }
      },
      {
        type   = "metric"
        x      = 16
        y      = 18
        width  = 8
        height = 6
        properties = {
          title  = "4. RDS Free Storage Space (Bytes)"
          region = var.aws_region
          view   = "timeSeries"
          period = 300
          stat   = "Minimum"
          metrics = [
            ["AWS/RDS", "FreeStorageSpace", "DBInstanceIdentifier", var.db_instance_identifier]
          ]
          annotations = {
            horizontal = [
              { label = "Low Storage Threshold", value = var.rds_free_storage_threshold_bytes }
            ]
          }
        }
      }
    ]
  })
}

# ==============================================================================
# 2. CloudWatch Logs Insights の保存クエリ（障害調査時にすぐ実行できるよう事前登録）
# ==============================================================================

# クエリ 1: ECS アプリの 5xx 応答と ERROR / Traceback の詳細
resource "aws_cloudwatch_query_definition" "app_5xx_errors" {
  name            = "${local.name}/app-5xx-and-errors"
  log_group_names = [var.ecs_log_group_name]

  query_string = <<-EOT
    fields @timestamp, @logStream, @message
    | filter @message like /ERROR|CRITICAL|Traceback|" 5[0-9]{2} /
    | sort @timestamp desc
    | limit 50
  EOT
}

# クエリ 2: /db の読み書きと処理時間の詳細（ALB のヘルスチェックは除外）
resource "aws_cloudwatch_query_definition" "app_slow_db" {
  name            = "${local.name}/app-slow-db-requests"
  log_group_names = [var.ecs_log_group_name]

  query_string = <<-EOT
    fields @timestamp, @logStream, @message
    | filter @message like /\/db/ and @message not like /ELB-HealthChecker/
    | parse @message /\((?<db_ms>[0-9.]+)ms\)/
    | sort @timestamp desc
    | limit 50
  EOT
}

# クエリ 3: WAF がブロックしたリクエストの詳細（us-east-1 の aws-waf-logs-* を検索）
resource "aws_cloudwatch_query_definition" "waf_blocked" {
  provider = aws.us_east_1

  name            = "${local.name}/waf-blocked-requests"
  log_group_names = [var.waf_log_group_name]

  query_string = <<-EOT
    fields @timestamp, action, terminatingRuleId, httpRequest.clientIp, httpRequest.httpMethod, httpRequest.uri, httpRequest.country
    | filter action = "BLOCK"
    | sort @timestamp desc
    | limit 50
  EOT
}
