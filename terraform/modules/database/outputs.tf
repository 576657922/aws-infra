# アプリが DB に接続するホスト名（IP は使わない）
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

# パスワードが入っている Secrets Manager の場所。パスワードそのものではない
output "master_user_secret_arn" {
  value = aws_db_instance.this.master_user_secret[0].secret_arn
}

# Step 3 の ECS が DB の SG ID を使う（送信ルール用）
output "security_group_id" {
  value = aws_security_group.db.id
}
