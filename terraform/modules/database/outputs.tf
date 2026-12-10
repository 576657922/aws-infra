# 应用连数据库用的主机名（不用记 IP）
output "endpoint" {
  value = aws_db_instance.this.address
}

output "db_instance_identifier" {
  value = aws_db_instance.this.identifier
}

output "port" {
  value = aws_db_instance.this.port
}

output "db_name" {
  value = aws_db_instance.this.db_name
}

# 密码放在 Secrets Manager 的哪里。只是地址，不是密码本身
output "master_user_secret_arn" {
  value = aws_db_instance.this.master_user_secret[0].secret_arn
}

# Step 3 的 ECS 要知道数据库安全组 ID（出站规则会用到）
output "security_group_id" {
  value = aws_security_group.db.id
}
