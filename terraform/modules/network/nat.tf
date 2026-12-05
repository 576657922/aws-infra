# NAT 网关要一个固定的公网 IP（Elastic IP）
resource "aws_eip" "nat" {
  for_each = toset(local.nat_az_ids)

  domain = "vpc"
  tags   = { Name = "${local.name}-eip-nat-${each.key}" }
}

# 放在 public 子网里，按小时收费（东京约 0.062 美元/小时）
resource "aws_nat_gateway" "this" {
  for_each = toset(local.nat_az_ids)

  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.public[each.key].id
  tags          = { Name = "${local.name}-nat-${each.key}" }

  # 大门先装好，NAT 才出得去
  depends_on = [aws_internet_gateway.this]
}
