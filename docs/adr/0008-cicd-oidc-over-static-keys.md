# ADR-0008: CI/CD の AWS 認証に GitHub Actions OIDC を採用し、長期アクセスキーを持たない

- ステータス: 採用
- 日付: 2026-12-09
- 関連: Step 0、Step 5、[ADR-0001 IaC ツール選定](0001-iac-terraform.md)、[ADR-0005 ECS Fargate 選定](0005-compute-ecs-fargate-vs-ec2-eks-lambda.md)

## 背景

Step 0〜4 まではローカル端末（IAM Identity Center の SSO セッション）から手動で `terraform plan` / `apply` とコンテナイメージのビルド・プッシュを行っていた。実務レベルの運用再現性と安全性を担保するため、変更をすべて Pull Request 起点の CI/CD へ移行する必要がある。要件は次のとおり。

- 公開リポジトリでありながら、GitHub Secrets に長期的な AWS アクセスキーを一切保存しないこと
- PR 段階でコード品質・シークレット混入・IaC セキュリティ設定ミス・`plan` 差分を自動可視化すること
- 普段は `envs/dev` を `destroy` して課金を止めているため、ドキュメント修正やマージだけで誤って dev 環境が立ち上がらないこと、また消し忘れを防ぐ夜間自動削除があること
- 外部フォーク PR からの悪意あるワークフロー実行や本番環境への不正変更を多層防御すること

## 料金（2026-12 時点）

| リソース / 機能 | 単価目安 | 運用方針 |
| :--- | :--- | :--- |
| GitHub Actions（公開リポジトリ・標準ランナー） | 無料 | PR 検証・手動 apply / deploy・夜間 destroy |
| AWS IAM OIDC プロバイダー・IAM ロール・STS | 無料 | `bootstrap/dev`・`bootstrap/prod` に常駐 |
| Terraform S3 ネイティブロック（`use_lockfile = true`） | 無料（極小 S3 リクエストのみ） | DynamoDB テーブル不要 |

## 決定

1. **GitHub Actions OIDC ＋ 2 ロール分離（`terraform/modules/account-bootstrap/oidc.tf`）**
   - `dev`・`prod` 各アカウントに GitHub OIDC プロバイダーと 2 つのロールを作成する。
   - **`pf-<env>-gha-plan`（最小権限）**: `ReadOnlyAccess` に加え、state バケットに対する `s3:ListBucket`、`*.tfstate` への `s3:GetObject`（読み取り専用）、および `*.tflock` への `GetObject` / `PutObject` / `DeleteObject`（ロック取得・解放のみ）を付与する。信頼ポリシーは `StringEquals` で `pull_request` と `ref:refs/heads/main` のみに限定し、job 側には `environment:` を付けない。
   - **`pf-<env>-gha-apply`（厳格な信頼条件）**: 信頼ポリシーを `StringEquals` で `environment:dev` または `environment:prod` に完全固定する。GitHub 側では `dev` / `prod` Environment のデプロイ対象ブランチを `main` に制限し、`prod` には `Required reviewers`（手動承認）を設定する。なお Phase 1 では複数層を横断構築する開発効率を優先し、ポリシー自体は一時的に `AdministratorAccess` とする（Phase 2 で permissions boundary またはカスタム最小権限ポリシーへ段階縮小する）。
   - **Immutable OIDC Subject 対応**: GitHub が 2026 年 7 月以降の新規・改名リポジトリに既定適用している不変主体形式（`repo:576657922@131113404/aws-infra@1480461783:...`）をそのまま `StringEquals` で固定し、リポジトリ名変更・削除後の乗っ取り（Repo-jacking）を防ぐ。

2. **4 本のワークフロー設計（`.github/workflows/`）**
   - **`terraform-plan.yml`**: `pull_request`（`main` 向け、パスフィルタ付き）のみで起動し、**`pull_request_target` は使用しない**。`gitleaks`（`fetch-depth: 0` で全履歴スキャン）→ `terraform fmt -check` → `tflint` → `trivy config --severity HIGH,CRITICAL` → OIDC で `plan` ロール取得 → `global/dev`・`envs/dev` の `validate` / `plan` を実行し、結果を PR の単一コメントへ自動更新する（フォーク PR はコメント書き込みを安全にスキップ）。Step 0〜2 の意図的な Trivy 例外 3 件は `.trivyignore.yaml` でファイル単位に限定管理する。
   - **`terraform-apply.yml`**: `workflow_dispatch`（`env`: `dev`/`prod`、`target`: `envs`/`global`）を基本とし、`push`（`main`）時はリポジトリ変数 `DEV_ENV_ACTIVE=true` が明示設定されている間のみ実行する。`cancel-in-progress: false` で途中中断による state 破損・孤立リソースを防ぐ。
   - **`app-deploy.yml`**: GitHub の x86 ランナー上で QEMU ＋ Buildx を使い `linux/arm64` イメージをビルドし、7 桁 commit SHA タグで不変 ECR（`IMMUTABLE`）へプッシュする（既存タグがあれば再ビルドをスキップして冪等に保つ）。その後 ECS タスク定義の新リビジョンを登録しサービスを更新する（Step 12 の回帰テスト用に `image_tag`・`fault_db_500`、停止中検証用に `push_only` 入力を用意）。`inputs.*` はすべてステップの `env:` 経由で渡し、コマンドインジェクションを防ぐ。
   - **`destroy-dev.yml`**: 手動および毎日 JST 02:00（`cron: "0 17 * * *"`、`SKIP_NIGHTLY_DESTROY=true` で一時抑止可）に `terraform/envs/dev` のみを削除し、`global/dev`・`bootstrap` には一切触れない。`terraform-apply.yml` と同一の `concurrency.group`（`terraform-state-dev-envs`）を共有し、適用と削除の同時衝突を防ぐ。

3. **公開リポジトリの保護設定**
   - `main` ブランチ保護ルールで「PR 必須」および「`Terraform Plan & Security Checks` 通過必須」を有効化。
   - 外部コラボレーターのフォーク PR ワークフローは承認必須とし、リポジトリ Secrets は 0 件を維持する。

## 理由

1. **長期クレデンシャル漏洩とローテーション負債の根絶**: OIDC なら AWS STS が最大 1 時間の短期認証情報を都度発行するため、Secrets 漏洩や鍵の棚卸し・ローテーション運用が不要になる。
2. **PR 段階の被害半径を最小化**: `plan` ロールは `tfstate` を書き換えられず AWS リソース変更権限も持たないため、万が一 PR の検証工程に問題があっても本番・開発環境を破壊できない。
3. **「毎日 destroy」運用との整合**: 通常のマージで自動 `apply` が走ると課金リソースが意図せず残る。`DEV_ENV_ACTIVE` ガードと夜間 `destroy-dev.yml` の組み合わせにより、自動化とコスト管理を両立できる。
4. **Terraform 側とアプリデプロイ側の責務分離**: Step 3 で `aws_ecs_service` に設定した `lifecycle { ignore_changes = [task_definition, desired_count] }` と `app-deploy.yml` を噛み合わせることで、インフラ変更とアプリリリースが互いを上書きしない。

## 検討した選択肢

- **A. GitHub Actions ＋ OIDC（`plan` / `apply` 2 ロール分離）**（採用）
- **B. IAM ユーザーの長期アクセスキーを GitHub Secrets に保存**: 設定は単純だが、公開リポジトリ運用では設定ミスや外部 Action 経由での漏洩リスクが高く、定期ローテーションの負担も残る。
- **C. 単一の OIDC ロールに `plan` / `apply` を共用し、`sub` にワイルドカード（`repo:owner/repo:*`）を使用**: 未レビューの作業ブランチや PR からでも変更ロールを引き受けられる状態になり、ブランチ保護や `prod` 承認ゲートを迂回できてしまうため不採用。
- **D. AWS CodePipeline / CodeBuild で完結**: AWS 内で閉じる利点はあるが、PR 上への `plan`・セキュリティスキャン結果のフィードバックや GitHub Environment 承認との統合が煩雑になり、小規模チームでは GitHub Actions の方がレビュー体験と保守性が高い。

## 再検討する条件

- Phase 2（Step 10）で本番アカウント運用を本格化する際、`pf-prod-gha-apply` に付与している `AdministratorAccess` をサービス単位のカスタムポリシーまたは Permissions Boundary へ縮小する。
- PR 単位で月額コスト差分を自動可視化したくなった場合、`terraform-plan.yml` に Infracost ステップを追加する。
- 企業案件で「外部 SaaS（GitHub ホストランナー）からプライベート VPC 内のリソースへ直接アクセスする」要件が出た場合、Self-hosted Runner または AWS CodeBuild（VPC 接続）を併用する。

## 結果・影響

- Step 5 の実機検証で以下を確認（証跡: `docs/reports/step5/`）：
  - PR #7 で `Terraform Plan & Security Checks`（Gitleaks 全履歴 / `fmt` / TFLint / Trivy / `global/dev plan` / `envs/dev plan`）が 6 項目すべて緑で完了し、PR への sticky コメントが原地更新された（`pr-plan-comment.png`）
  - PR #7 マージ時は `DEV_ENV_ACTIVE` 未設定のため `Terraform Apply #1` が自動スキップされ、誤課金を防止できた（`actions-all-green.png`）
  - `main` からの手動実行で `Terraform Apply`（`global/dev`）・`App Deploy`（ARM64 イメージ `bfe2322` を ECR へプッシュ）・`Destroy Dev`（`envs/dev` 0 リソース検知で安全スキップ）の全ワークフローが OIDC 認証で正常終了した（`actions-all-green.png`）
  - GitHub Repository Secrets / Environment Secrets ともに 0 件を維持（`github-secrets-empty.png`）、`gitleaks` 全履歴スキャン 0 件

## 出典

- AWS IAM: GitHub Actions 向け OIDC ID プロバイダー設定: https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_create_for-idp_oidc.html
- GitHub Docs: AWS での OpenID Connect の構成（Immutable subject claims を含む）: https://docs.github.com/actions/security-for-github-actions/security-hardening-your-deployments/configuring-openid-connect-in-amazon-web-services
- Terraform S3 Backend（`use_lockfile` ネイティブロック）: https://developer.hashicorp.com/terraform/language/backend/s3
