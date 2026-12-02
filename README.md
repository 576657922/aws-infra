# AWS Infrastructure Portfolio

> 本番運用を想定した AWS 基盤の IaC・CI/CD・監視・障害試験ポートフォリオ（Work in Progress）

## 構成概要（予定）

- **入口**: Route 53 + CloudFront + AWS WAF + VPC Origins → Internal ALB（ALB 非公開）
- **計算 / データ**: ECS on Fargate（2 AZ, ECS Exec）+ RDS for PostgreSQL（Isolated Subnet, Secrets Manager 管理）
- **IaC / CI/CD**: Terraform（S3 backend + `use_lockfile = true`）+ GitHub Actions OIDC（長期アクセスキーなし）
- **運用 / 検証**: CloudWatch + SNS + Amazon Q Developer in chat applications（Slack）+ k6 負荷試験 + AWS FIS 障害試験

## ディレクトリ構成

- `terraform/bootstrap/` — アカウント別 state バケット・OIDC・Budgets（常駐）
- `terraform/global/` — Route 53 ホストゾーン・ACM 証明書・ECR・KMS CMK（常駐）
- `terraform/modules/` — 再利用可能な Terraform モジュール群
- `terraform/envs/` — `dev` / `prod` 環境（検証時のみ構築・終了後 destroy）
- `terraform/security/` — マルチアカウントセキュリティ運用（Phase 2）
- `docs/` — 構成図・ADR・監視設計・Runbook・各種試験レポート・コスト試算・踩坑ログ
- `app/` — 最小検証用コンテナ（`/health`, `/db`）
- `loadtest/` — k6 負荷試験スクリプト
