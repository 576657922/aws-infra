# AWS インフラ ポートフォリオ（ECS Fargate + RDS / Terraform / 障害試験つき）

> 本番運用を想定した Web アプリ基盤を、Terraform・GitHub Actions・CloudWatch・AWS FIS で一人で設計・構築・検証した記録です。
> 「作って終わり」ではなく、**障害を実際に注入して復旧時間を測り、見つかった問題を直して再試験**するところまでやっています。
> 第 1 フェーズ（dev 環境での構築と検証）は完了。第 2 フェーズ（prod 上線・マルチアカウント統制）は進行中です。

🎬 デモ動画（約 2 分 30 秒、AZ 障害注入 → Slack 通知 → 自動復旧）。試験記録は [docs/reports/step9](docs/reports/step9/README.md)

https://github.com/user-attachments/assets/ea76696e-6d6a-4466-9092-b8fbcdcbb867

📝 解説記事（Zenn）: [RDS のフェイルオーバーで、DB を見ないはずの /health まで落ちた話](https://zenn.dev/chinn/articles/c3f478f4012830) / [Reachability Analyzer で宛先を IGW にしたら、NAT 経由の経路まで「到達不可」になった](https://zenn.dev/chinn/articles/7093eba544470a)

![構成図](docs/architecture/architecture.png)

| 指標 | 実測 | 根拠 |
| :--- | :--- | :--- |
| ECS タスク 1 台停止からの復旧 | **71 秒**で 2 台 healthy、利用者への影響なし | [報告 02](docs/reports/step7/02-障害試験-ECSタスク停止.md) |
| RDS Multi-AZ フェイルオーバー | 改修前 **全面停止 77 秒** → 改修後 `/health` 失敗 **0 件**、`/db` の 500 は約 11 秒 | [報告 04](docs/reports/step7/04-障害試験-RDSフェイルオーバー.md) |
| AZ 分断（FIS で NACL 差し替え） | 利用者影響 約 54 秒、その後は自動で回避 | [報告 03](docs/reports/step7/03-障害試験-AZ分断.md) |
| PITR リストア | **11 分 42 秒**、7,885 行が完全一致 | [報告 05](docs/reports/step7/05-リストア試験-PITR.md) |
| アラーム → Slack 到達 | 約 4〜5 秒（6 件すべて） | [Step 7 まとめ](docs/reports/step7/README.md) |
| コスト | 実績 **$2.93**（12/1〜12/11）、dev 約 $0.16 / 時間、prod 規格 24h 運用で約 $191 / 月 | [docs/cost.md](docs/cost.md) |

## 成果物一覧

客先案件の納品物と同じ構成で、設計 → 構築 → 試験 → 運用の各工程の成果物を揃えています。

| 工程 | 成果物 | 内容 |
| :--- | :--- | :--- |
| 基本設計 | [基本設計書](docs/design/01_基本設計書.md)（PF-DES-001） | 構成、非機能要件（可用性・性能・運用・セキュリティ・コスト）、環境差異、課題管理表 |
| 詳細設計 | [パラメータシート](docs/design/02_パラメータシート.md)（PF-DES-002、[Excel 版](docs/design/02_パラメータシート.xlsx)） | リソースごとの設定値（dev / prod） |
| 基本設計 | [非機能要件一覧・要件対応表](docs/design/03_非機能要件一覧・要件対応表.md)（PF-DES-003） | 要件 ID ごとに、実装した Terraform リソース・ADR・試験結果を対応付け |
| 詳細設計 | [監視設計書](docs/operations/監視設計.md) | アラーム 12 本のしきい値・重要度・通知先 |
| 設計判断 | [ADR](docs/adr/) 10 本 | 技術選定の比較と理由 |
| 構築 | `terraform/`、`.github/workflows/` | IaC と CI/CD |
| 試験 | [試験成績書（負荷・障害・リストア）](docs/reports/step7/README.md) | 目標値と実測値、発見した問題と改修、再試験 |
| 運用 | [Runbook](docs/operations/runbook/README.md) 7 本 | アラームごとの初動手順 |
| 運用 | [作業手順書・切戻し手順書](docs/operations/作業手順書_環境構築・リリース・削除（切戻し手順含む）.md)（PF-OPS-PRC-001） | 環境構築・アプリリリース・環境削除の手順、確認ポイント、切戻し条件と手順 |
| 運用 | [障害報告書・再発防止策](docs/operations/障害報告書_RDSフェイルオーバー時の全面停止.md)（PF-OPS-INC-001） | RDS フェイルオーバー試験で起きた全面停止の原因、恒久対策、効果確認 |
| 運用 | [コスト報告](docs/cost.md) | 実績、見積り、削減策 |

---

## 目次

1. [構成](#構成)
2. [設計方針](#設計方針)
3. [非機能要件への対応](#非機能要件への対応)
4. [技術選定（ADR）](#技術選定adr)
5. [CI/CD](#cicd)
6. [運用・監視](#運用監視)
7. [障害試験の結果と、見つけて直した問題](#障害試験の結果と見つけて直した問題)
8. [コスト](#コスト)
9. [未対応・今後の課題](#未対応今後の課題)
10. [ディレクトリ構成と使い方](#ディレクトリ構成と使い方)

---

## 構成

リクエストの流れ: **Route 53 → CloudFront（+ WAF）→ VPC origin → Internal ALB → ECS on Fargate → RDS for PostgreSQL**

| 層 | サービス | ポイント |
| :--- | :--- | :--- |
| DNS / エッジ | Route 53、CloudFront、AWS WAF、ACM（us-east-1） | TLS は CloudFront で終端。WAF は IP 評価・共通ルール・レート制限 |
| 入口 | CloudFront VPC origins → Internal ALB | **ALB にパブリック IP がない**。ALB の SG は CloudFront の VPC origin 用 SG からの :80 だけ許可 |
| 計算 | ECS on Fargate（ARM64）× 2 AZ | タスク SG は ALB SG からの :8080 だけ。CPU 追従の Auto Scaling、調査は ECS Exec（踏み台なし） |
| データ | RDS for PostgreSQL 17 | Isolated サブネット（インターネットへの経路なし）、保存時暗号化、パスワードは Secrets Manager（RDS 管理）。prod 規格は Multi-AZ |
| ネットワーク | VPC 10.10.0.0/16、3 層 × 2 AZ | AZ は ID で指定（`apne1-az1` / `apne1-az4`、VPC origins 非対応の `apne1-az3` を避ける）。外向きは NAT + S3 Gateway Endpoint |
| 運用 | CloudWatch、SNS、Amazon Q Developer in chat applications、AWS FIS | アラーム 12 本を東京と us-east-1 の 2 リージョンで Slack へ。FIS 実験テンプレートも Terraform 管理 |

構成図の元ファイル: [`docs/architecture/architecture.drawio`](docs/architecture/architecture.drawio)（draw.io + AWS 公式アイコン）

## 設計方針

- **全部コードで作り、使わないときは消す**: 常駐層（state バケット・Route 53・ECR）以外は `terraform apply` で作り、終わったら `destroy`。毎日 02:00 JST に GitHub Actions が自動で `destroy` する
- **公開面を最小にする**: インターネットから届くのは CloudFront だけ。ALB・タスク・DB はすべてプライベート
- **長期の認証情報を持たない**: GitHub Actions は OIDC で一時クレデンシャルを取得。DB パスワードも人が見ない（RDS 管理の Secrets Manager）
- **測ってから直す**: 目標値を先に決め、FIS と k6 で実測し、「目標 / 実測」を報告書に残す

## 非機能要件への対応

| 観点 | 対応 | 検証 |
| :--- | :--- | :--- |
| 可用性 | 2 AZ、ALB ヘルスチェック、ECS Auto Scaling、RDS Multi-AZ（prod 規格） | FIS でタスク停止・AZ 分断・DB フェイルオーバーを実施（[Step 7](docs/reports/step7/README.md)） |
| バックアップ / 復旧 | 自動バックアップ + PITR、AWS Backup（任意） | PITR で新インスタンスへ復元し、件数と時刻を照合（[報告 05](docs/reports/step7/05-リストア試験-PITR.md)） |
| セキュリティ | SG の連鎖（CloudFront → ALB → タスク → DB）、WAF、OIDC、KMS 暗号化、pre-commit（terraform fmt / tflint / gitleaks）と CI（tflint / Trivy） | Reachability Analyzer で DB 層が外に出られないことを確認（[Step 1](docs/reports/step1/)） |
| 運用 | 経路に沿った 4 層アラーム、ダッシュボード、Logs Insights の保存クエリ、Runbook 7 本 | 全タスク停止で発報と Slack 到達を確認（[Step 6](docs/reports/step6/README.md)） |
| コスト | 時間課金リソースは使う時間だけ。月予算 $30 と異常検知、コスト配分タグ | Cost Explorer の実績と Pricing の見積り（[docs/cost.md](docs/cost.md)） |

## 技術選定（ADR）

| # | 決めたこと | 主な比較対象 |
| :--- | :--- | :--- |
| [0001](docs/adr/0001-iac-terraform.md) | IaC は Terraform | CloudFormation / CDK |
| [0002](docs/adr/0002-network-tiers.md) | ネットワークは public / private-app / isolated-db の 3 層 | 2 層 |
| [0003](docs/adr/0003-egress-nat-vs-vpc-endpoint.md) | 外向きは NAT + S3 Gateway Endpoint | Interface Endpoint |
| [0004](docs/adr/0004-rds-postgresql-vs-aurora.md) | DB は RDS for PostgreSQL | Aurora |
| [0005](docs/adr/0005-compute-ecs-fargate-vs-ec2-eks-lambda.md) | 計算は ECS on Fargate（ARM64） | EC2 / EKS / Lambda |
| [0006](docs/adr/0006-debugging-ecs-exec-vs-bastion.md) | 調査は ECS Exec | 踏み台サーバー |
| [0007](docs/adr/0007-edge-cloudfront-vpc-origins-no-public-alb.md) | 入口は CloudFront + VPC origins + WAF、ALB は非公開 | パブリック ALB + カスタムヘッダー |
| [0008](docs/adr/0008-cicd-oidc-over-static-keys.md) | CI/CD の認証は OIDC | IAM ユーザーのアクセスキー |
| [0009](docs/adr/0009-monitoring-dual-region-alarms-and-chat-notification.md) | 4 層アラーム、2 リージョンの SNS → Slack | メール通知のみ |
| [0010](docs/adr/0010-health-check-depth-and-alb-subnet.md) | ヘルスチェックは浅いまま、AZ 障害には ALB サブネット分離で対応 | 深いヘルスチェック |

## CI/CD

| ワークフロー | タイミング | 内容 |
| :--- | :--- | :--- |
| `terraform-plan` | PR | fmt / validate / tflint / Trivy → `plan` の結果を PR にコメント。**plan ロールは state の読み取りと `.tflock` の書き込みだけ** |
| `terraform-apply` | 手動（環境・レイヤーを選択） | `apply`。prod は GitHub Environments の手動承認が必要 |
| `app-deploy` | 手動 | ARM64 イメージをビルドして ECR（タグ不変）へ push、ECS サービスを更新 |
| `destroy-dev` | 毎日 02:00 JST | dev 環境を自動で `destroy`（消し忘れ防止） |

state は環境ごとの S3 バケット（`use_lockfile = true`、DynamoDB なし）。アカウントは management / dev / prod を AWS Organizations で分けています。証跡: [Step 5](docs/reports/step5/)

## 運用・監視

- [監視設計書](docs/operations/監視設計.md): 入口（CloudFront）→ ALB → ECS → RDS の順に 12 本。重要度と初動の目安つき
- [Runbook](docs/operations/runbook/README.md): アラームごとに「最初に見る場所 → 切り分け → 対処」
- CloudFront のメトリクスは us-east-1 にしかないため、通知用 SNS も 2 リージョンに置いています

## 障害試験の結果と、見つけて直した問題

詳細と目標 / 実測の一覧: [docs/reports/step7/README.md](docs/reports/step7/README.md)

**一番の発見: DB フェイルオーバーで、DB を見ない `/health` まで止まった**

1. FIS で RDS を強制フェイルオーバーしたところ、全面停止が 77 秒続き、DB の切り替えが終わっても自動では戻らなかった
2. 原因（推定）: クエリにタイムアウトがなく、gunicorn の全スレッドが消えた旧プライマリへの応答待ちで止まった。ALB からは「遅いだけ」に見え、**5xx が 0 件でアラームも鳴らなかった**
3. 対処: クライアント側に `tcp_user_timeout` と TCP keepalive を設定（DB 側の `statement_timeout` だけでは DB が消えたときに効かない）。あわせて gunicorn の keep-alive を ALB のアイドルタイムアウトより長くした
4. 再試験: `/health` の失敗 0 件、`/db` の 500 は約 11 秒だけ、タスクの入れ替えも不要になった

経緯は Zenn の記事にもまとめています: [RDS のフェイルオーバーで、DB を見ないはずの /health まで落ちた話](https://zenn.dev/chinn/articles/c3f478f4012830)

ほかの発見（ALB とタスクが同じサブネットにあるため AZ 分断で「healthy だが使えない」タスクが残る、短時間の負荷にスケールアウトが間に合わない など）と対応方針は各報告書と [ADR-0010](docs/adr/0010-health-check-depth-and-alb-subnet.md) に書いています。つまずいた点は [開発ログ](docs/journal.md) に 21 件残しています。

## コスト

- 実績: 2026-12-01〜12-11 で **$2.93**（環境は使うときだけ `apply`、終わったら `destroy`）
- dev 環境: 約 **$0.16 / 時間**（prod 規格では約 $0.26 / 時間）
- prod 規格を 24 時間 × 1 か月: 約 **$191 / 月** + 従量。半分は NAT Gateway 2 台
- 詳細・下げ方（NAT と Interface Endpoint の損益分岐、Fargate Spot、Graviton など）: [docs/cost.md](docs/cost.md)

## 未対応・今後の課題

期限と状態は[基本設計書 §9 課題管理表](docs/design/01_基本設計書.md#9-課題管理表)で管理しています。

- **外形監視**: 「応答がない」障害は 5xx のアラームで拾えなかった。CloudWatch Synthetics などで外から叩く監視を足す
- **ALB 専用サブネット**: AZ 分断時の取りこぼしをなくすため、prod 上線前に ALB をタスクと別のサブネットへ移す（ADR-0010）
- **スケールアウトの速さ**: ステップスケーリングや最小台数の見直し
- `RunningTaskCount < DesiredTaskCount` のアラームがタスク起動失敗で発報しなかった件の原因調査
- 第 2 フェーズ: prod 上線と SCP、Security Hub / GuardDuty と自動修復、Blue/Green デプロイ、東京 → 大阪の DR（任意）

## ディレクトリ構成と使い方

```
terraform/
  bootstrap/   アカウント別の state バケット・OIDC ロール・予算（常駐）
  global/      Route 53 ホストゾーン・ACM・ECR（常駐）
  modules/     network / database / ecs-service / edge / monitoring / fis / account-bootstrap
  envs/        dev / prod（検証のときだけ作って destroy）
app/           検証用の最小アプリ（Flask + gunicorn、/health と /db）
loadtest/      k6 スクリプトと集計
docs/
  design/        基本設計書・パラメータシート
  architecture/  構成図（.drawio / .png）
  adr/           技術選定の記録
  operations/    監視設計書・Runbook
  reports/       各 Step の検証報告と証跡
  cost.md        コスト
  journal.md     開発ログ（つまずきと対処）
```

dev 環境の構築（要 AWS SSO ログイン）:

```sh
cd terraform/envs/dev
cp terraform.tfvars.example terraform.tfvars
AWS_PROFILE=dev terraform init
AWS_PROFILE=dev terraform apply
AWS_PROFILE=dev terraform destroy
```

## 改訂履歴

| 版数 | 改訂日 | 改訂内容 |
| :--- | :--- | :--- |
| 1.0 | 2026-12-12 | 第 1 フェーズ（dev 環境での構築・試験）完了版 |
| 1.1 | 2026-12-13 | Zenn の解説記事へのリンクを追加 |
| 1.2 | 2026-12-14 | 成果物一覧に要件対応表・作業手順書・障害報告書を追加 |
