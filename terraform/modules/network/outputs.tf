output "vpc_id" {
  value = aws_vpc.this.id
}

output "vpc_cidr" {
  value = aws_vpc.this.cidr_block
}

output "internet_gateway_id" {
  value = aws_internet_gateway.this.id
}

# リストの順序は az_ids と同じ
output "public_subnet_ids" {
  value = [for id in var.az_ids : aws_subnet.public[id].id]
}

output "app_subnet_ids" {
  value = [for id in var.az_ids : aws_subnet.app[id].id]
}

output "db_subnet_ids" {
  value = [for id in var.az_ids : aws_subnet.db[id].id]
}

output "app_route_table_ids" {
  value = [for id in var.az_ids : aws_route_table.app[id].id]
}

output "db_route_table_id" {
  value = aws_route_table.db.id
}

output "nat_gateway_ids" {
  value = [for id in local.nat_az_ids : aws_nat_gateway.this[id].id]
}

output "flow_log_bucket" {
  value = aws_s3_bucket.flow_logs.bucket
}
