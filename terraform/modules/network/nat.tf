# NAT Gateway 用の固定パブリック IP（Elastic IP）
resource "aws_eip" "nat" {
  for_each = toset(local.nat_az_ids)

  domain = "vpc"
  tags   = { Name = "${local.name}-eip-nat-${each.key}" }
}

# public サブネットに置く。時間課金（東京で約 $0.062 / 時間）
resource "aws_nat_gateway" "this" {
  for_each = toset(local.nat_az_ids)

  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.public[each.key].id
  tags          = { Name = "${local.name}-nat-${each.key}" }

  # IGW が先にないと NAT から外に出られない
  depends_on = [aws_internet_gateway.this]
}
