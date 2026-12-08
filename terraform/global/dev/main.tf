locals {
  name = "${var.prefix}-dev"
}

# 私有镜像仓库：三个标配安全与成本设置
resource "aws_ecr_repository" "app" {
  name = "${local.name}-app"

  # 1. 标签不可变：同一个版本号（如 v0.1.0 或 git SHA）不允许覆盖，便于审计和回滚
  image_tag_mutability = "IMMUTABLE"

  # 2. 推送时自动做漏洞扫描
  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = { Name = "${local.name}-app" }
}

# 3. 生命周期策略：自动清理未打标签的中间层和超过保留数的旧镜像，防止存储费堆积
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
