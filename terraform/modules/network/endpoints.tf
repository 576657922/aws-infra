# S3 への無料の経路。Gateway 型は時間課金がなく、ルートテーブルに S3 向けのルートを 1 本足すだけ。
# ECR・Logs・Secrets Manager の Interface 型 Endpoint は「時間 × AZ」で課金されるため、
# 今は作らない。理由は ADR に記載。
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${local.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [for rt in aws_route_table.app : rt.id]

  tags = { Name = "${local.name}-vpce-s3" }
}
