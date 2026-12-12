locals {
  name = "${var.prefix}-dev"
}

# プライベートなイメージリポジトリ。セキュリティとコストの基本設定 3 つ
resource "aws_ecr_repository" "app" {
  name = "${local.name}-app"

  # 1. タグ不変: 同じタグ（v0.1.0 や git SHA）の上書きを禁止し、監査とロールバックをしやすくする
  image_tag_mutability = "IMMUTABLE"

  # 2. push 時に脆弱性スキャン
  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = { Name = "${local.name}-app" }
}

# 3. ライフサイクルポリシー: タグなしイメージと保持数を超えた古いイメージを自動削除し、保存料金を抑える
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Expire untagged images older than 1 day"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 1
        }
        action = {
          type = "expire"
        }
      },
      {
        rulePriority = 2
        description  = "Keep only the last ${var.ecr_keep_image_count} images"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = var.ecr_keep_image_count
        }
        action = {
          type = "expire"
        }
      }
    ]
  })
}
