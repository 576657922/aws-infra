# 去 S3 的免费小路。Gateway 型不按小时收费，只是往路由表里加一条去 S3 的路由。
# ECR、Logs、Secrets Manager 的 Interface 型 Endpoint 按“小时 × AZ”收费，
# 先不开，理由写在 ADR 里。
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${local.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [for rt in aws_route_table.app : rt.id]

  tags = { Name = "${local.name}-vpce-s3" }
}
