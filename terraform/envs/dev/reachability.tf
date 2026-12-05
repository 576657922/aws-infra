# Step 1 的验收：用 VPC Reachability Analyzer 证明
#   db 子网 → Internet Gateway：不通（path_found = false）
#   app 子网 → 互联网上的 IP：通（经过 NAT 和 IGW，path_found = true，当对照组）
# 终点设成 IGW 时，分析器只看"能不能直接走 IGW 出去"，不会绕经 NAT，
# 所以 app 的终点用公网 IP，分析器才会顺着 NAT → IGW 找路。
# Reachability Analyzer 的起点必须是具体资源，
# 所以在两个子网里各放一块空网卡（ENI，不收费）当探针。

locals {
  probe_internet_ip = "8.8.8.8"
}

resource "aws_security_group" "probe" {
  count = var.enable_reachability_check ? 1 : 0

  name        = "${var.prefix}-dev-sg-reachability-probe"
  description = "Probe ENI for Reachability Analyzer"
  vpc_id      = module.network.vpc_id
}

# 出站全开：让结果只取决于路由表，而不是被安全组挡住
resource "aws_vpc_security_group_egress_rule" "probe_all" {
  count = var.enable_reachability_check ? 1 : 0

  security_group_id = aws_security_group.probe[0].id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_network_interface" "probe" {
  for_each = var.enable_reachability_check ? {
    db  = module.network.db_subnet_ids[0]
    app = module.network.app_subnet_ids[0]
  } : {}

  subnet_id       = each.value
  security_groups = [aws_security_group.probe[0].id]
  tags            = { Name = "${var.prefix}-dev-eni-probe-${each.key}" }
}

resource "aws_ec2_network_insights_path" "to_igw" {
  for_each = aws_network_interface.probe

  source   = each.value.id
  protocol = "tcp"
  tags     = { Name = "${var.prefix}-dev-path-${each.key}-to-${each.key == "db" ? "igw" : "internet"}" }

  # db：终点是 IGW 这个资源
  destination      = each.key == "db" ? module.network.internet_gateway_id : null
  destination_port = each.key == "db" ? 443 : null

  # app：终点不是 AWS 资源，而是互联网上的地址，只能写在 filter_at_source 里
  dynamic "filter_at_source" {
    for_each = each.key == "app" ? [1] : []
    content {
      destination_address = local.probe_internet_ip
      destination_port_range {
        from_port = 443
        to_port   = 443
      }
    }
  }
}

resource "aws_ec2_network_insights_analysis" "to_igw" {
  for_each = aws_ec2_network_insights_path.to_igw

  network_insights_path_id = each.value.id
  wait_for_completion      = true
}
