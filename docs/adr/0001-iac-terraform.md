# ADR-0001: IaC は Terraform にする（CloudFormation / CDK は使わない）

- ステータス: 採用
- 日付: 2026-12-08
- 関連: Step 0〜4、[ADR-0002 ネットワーク 3 層](0002-network-tiers.md)、[ADR-0007 入口層](0007-edge-cloudfront-vpc-origins-no-public-alb.md)

## 背景

本リポジトリの AWS リソースはすべてコードで作り、`apply` / `destroy` を何度でも再現できるようにする。要件は次のとおり。

- **3 アカウント**（management / dev / prod）に分けて構築し、state もアカウントごとに分けること
- **ライフサイクルで state を分ける**こと。常駐層（`bootstrap`・`global`）は残し、時間課金のある `envs` 層だけを毎日 `destroy` する
- **1 つの構成で 2 リージョンを扱う**こと。本体は東京（`ap-northeast-1`）、CloudFront 用の ACM 証明書と WAF は `us-east-1` に置く（Step 4）
- 変更内容を **PR 上で事前に確認**できること（Step 5 で GitHub Actions の `plan` を PR に出す）
- 長期アクセスキーを使わず、GitHub Actions から **OIDC** で実行できること

## 決定

- IaC ツールは **Terraform**（`required_version >= 1.11`、AWS provider `~> 6.4`）を使う。
- state は **S3 backend**（アカウントごとのバケット `pf-<env>-tfstate-<アカウントID>`、バージョニング・暗号化・パブリックアクセスブロック）に置き、ロックは **S3 ネイティブロック `use_lockfile = true`** を使う。DynamoDB テーブルは作らない。
- state の単位は「アカウント × ライフサイクル」で分ける。

| 層 | ディレクトリ | state の置き場所 | 平常時 |
| :--- | :--- | :--- | :--- |
| bootstrap | `terraform/bootstrap/{management,dev,prod}` | management はローカル、dev / prod は各アカウントの S3 | 常駐 |
| global | `terraform/global/dev`（prod は後続 Step） | 各アカウントの S3（`global/<env>/terraform.tfstate`） | 常駐 |
| env | `terraform/envs/dev`（prod は Step 10） | 各アカウントの S3 | 使ったら `destroy` |

- 共通部品は `terraform/modules/`（network / database / ecs-service / edge）にまとめ、dev と prod は同じモジュールを変数違いで呼ぶ。
- ローカルでは `pre-commit` で `terraform fmt`・`tflint`・`gitleaks` を実行する。

## 理由

1. **state を自分で分けられる**: Terraform は「ディレクトリ 1 つ = state 1 つ」なので、常駐層と使い捨て層を物理的に分けられる。`envs/dev` を `destroy` しても、ECR のイメージや Route 53 のホストゾーン、ACM 証明書（`global/dev`）は消えない。
2. **リージョンをまたぐ構成が 1 回の `apply` で済む**: provider の `alias`（`aws.us_east_1`）を使えば、東京の ALB と `us-east-1` の WAF・証明書を同じ構成の中で参照できる。CloudFormation ではスタックがリージョン単位なので、リージョンごとにスタックを分けて出力値を受け渡す必要がある。
3. **`plan` で差分が読みやすい**: 「何が作られ、何が変わり、何が消えるか」がリソース単位で表示される。毎日の `destroy` / `apply` でも、Step 5 で PR に `plan` を貼るときも、レビューしやすい。
4. **転職市場での汎用性**: Terraform は AWS 以外のクラウドや SaaS（DNS、監視など）でも使われており、案件で採用されていることが多い。CDK の経験は、`aws/aws-cdk-cli` へのコントリビュート（[PR #2146](https://github.com/aws/aws-cdk-cli/pull/2146)、マージ済み）で別途示せるので、本ポートフォリオでは Terraform を選び、両方を扱えることを示す。
5. **S3 ネイティブロック**: Terraform 1.11 で `use_lockfile` が正式機能になり、DynamoDB によるロックは非推奨になった。ロック用のテーブルが不要になり、bootstrap で作るリソースが減る。

## 検討した選択肢

- **A. Terraform**（採用）
- **B. AWS CloudFormation**: AWS 純正で、state は AWS 側が管理するので state バケットの準備がいらない。変更セット（Change Set）による事前確認やドリフト検出もある。一方、スタックがリージョン単位で、`us-east-1` の証明書・WAF を東京のスタックから使うにはスタック分割と値の受け渡しが必要。YAML の記述量も多く、モジュール化の仕組み（ネストスタック、モジュール）は Terraform のモジュールより扱いにくい。
- **C. AWS CDK**: TypeScript などで書け、L2 コンストラクトで少ないコードから多くのリソースを作れる。実体は CloudFormation テンプレートを生成するので、B のリージョン単位の制約はそのまま残る（`crossRegionReferences` で回避はできるが、裏で SSM パラメータやカスタムリソースが増える）。また、抽象度が高い分「最終的にどんなリソースができるか」がコードから読み取りにくく、インフラ学習とレビューの教材には向かないと判断した。
- **D. 手作業（マネジメントコンソール）**: 毎日の `destroy` / 再構築ができず、設定の証跡も残らないので対象外。

## Terraform を選んだことによるリスクと対策

| リスク | 対策 |
| :--- | :--- |
| state ファイルに機密値が平文で入る | DB パスワードは `manage_master_user_password = true` で RDS と Secrets Manager に任せ、state に入れない（ADR-0004）。state バケットは暗号化・パブリックアクセスブロック・TLS 必須 |
| state の破損・誤削除 | バケットのバージョニングを有効化。`destroy` は `envs` 層だけで行う |
| 同時実行による state の競合 | `use_lockfile = true` でロック。CI でも同じ backend を使う |
| 新しい AWS 機能への対応が遅れることがある | provider は `~> 6.4` で固定し、`.terraform.lock.hcl` をコミット。必要な機能があるときだけ上げる |
| ライセンス（2023 年に BSL 1.1 へ変更） | 自社利用・本ポートフォリオでの利用は対象外の制限なので影響なし。必要なら互換の OpenTofu に移行できる |

## 再検討する条件

- 参画先の案件や組織の標準が CloudFormation / CDK の場合（そちらに合わせる。CDK は上記 PR の経験あり）
- AWS アカウントやリージョンが大きく増え、Organizations と連携した一括展開（CloudFormation StackSets）のほうが運用が楽になる場合
- アプリ開発者がインフラも同じ言語（TypeScript など）で書きたい体制になった場合（CDK を検討）

## 結果・影響

- Step 0〜4 をすべて Terraform で構築し、`envs/dev` は Step 4 時点で `67 to add` → 検証 → `67 destroyed` を問題なく繰り返せている。
- 常駐層（state バケット、OIDC、ECR、ホストゾーン、ACM）は `destroy` の影響を受けず、毎日の作り直しでも DNS の再委任や証明書の再発行は不要だった。
- Step 5 で GitHub Actions から OIDC で `plan` / `apply` を実行する。

## 出典

- Terraform S3 backend（`use_lockfile`）: https://developer.hashicorp.com/terraform/language/backend/s3
- Terraform v1.11 アップグレードガイド（DynamoDB ロックの非推奨）: https://developer.hashicorp.com/terraform/language/v1.11.x/upgrade-guides
- AWS CDK `crossRegionReferences`: https://docs.aws.amazon.com/cdk/api/v2/docs/aws-cdk-lib.StackProps.html
- HashiCorp ライセンス変更（BSL 1.1）: https://www.hashicorp.com/en/license-faq
