# Step 1 の検証: VPC Reachability Analyzer で次を確認する
#   db サブネット → Internet Gateway: 到達不可（path_found = false）
#   app サブネット → インターネット上の IP: 到達可（NAT と IGW 経由、path_found = true。対照群）
# 宛先を IGW にすると「IGW から直接出られるか」だけを調べ、NAT 経由の経路は見ない。
# そのため app の宛先はパブリック IP にして、NAT → IGW の経路を探させる。
# Reachability Analyzer の送信元は具体的なリソースである必要があるため、
# 両サブネットに空の ENI（無料）を 1 つずつ置いて探針にする。

locals {
  probe_internet_ip = "8.8.8.8"
}

resource "aws_security_group" "probe" {
  count = var.enable_reachability_check ? 1 : 0

  name        = "${var.prefix}-dev-sg-reachability-probe"
  description = "Probe ENI for Reachability Analyzer"
  vpc_id      = module.network.vpc_id
}

# 送信はすべて許可: 結果が SG ではなくルートテーブルだけで決まるようにする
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

  # db: 宛先は IGW リソース
  destination      = each.key == "db" ? module.network.internet_gateway_id : null
  destination_port = each.key == "db" ? 443 : null

  # app: 宛先は AWS リソースではなくインターネット上のアドレスなので、filter_at_source に書く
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
