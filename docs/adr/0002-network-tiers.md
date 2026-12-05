# ADR-0002: ネットワークを 3 層に分ける（public / private-app / isolated-db）

- ステータス: 採用
- 日付: 2026-12-04
- 関連: Step 1、[ADR-0003 外向き通信](0003-egress-nat-vs-vpc-endpoint.md)

## 背景

- 構成は CloudFront（VPC origins）→ internal ALB → ECS on Fargate → RDS for PostgreSQL。インターネットからの入口は CloudFront だけにして、ALB・タスク・DB はプライベート IP だけで動かす。
- ECS タスクは ECR・CloudWatch Logs・Secrets Manager などへの外向き通信が必要。RDS は外向き通信がいらない（パッチ適用やバックアップは AWS 側の管理プレーンが行う）。
- AZ は 2 つ使う。AZ 名（`ap-northeast-1a` など）と実際の AZ の対応はアカウントごとに違うので、**AZ ID で指定**する。`apne1-az3` は CloudFront VPC origins が東京で対応していないので使わない。dev は `apne1-az1` と `apne1-az4`。

## 決定

| 層 | 置くもの | `0.0.0.0/0` の行き先 | dev（`10.10.0.0/16`） | prod（`10.20.0.0/16`） |
| :--- | :--- | :--- | :--- | :--- |
| `public` | NAT Gateway | Internet Gateway | `10.10.0.0/24`、`10.10.1.0/24` | `10.20.0.0/24`、`10.20.1.0/24` |
| `private-app` | internal ALB、ECS タスク | NAT Gateway（S3 は Gateway Endpoint） | `10.10.10.0/24`、`10.10.11.0/24` | `10.20.10.0/24`、`10.20.11.0/24` |
| `isolated-db` | RDS | **なし**（`local` のみ） | `10.10.20.0/24`、`10.10.21.0/24` | `10.20.20.0/24`、`10.20.21.0/24` |

- ルートテーブルは、public が 1 枚、private-app が AZ ごとに 1 枚（AZ ごとに別の NAT を向けられるように）、isolated-db が 1 枚でルートを 1 本も書かない。
- VPC のデフォルトセキュリティグループはルールを空にする（`aws_default_security_group` を宣言だけする）。うっかり使っても何も通らない。
- サブネットはすべて `/24`。第 3 オクテットで層がわかるようにした（0x = public、1x = app、2x = db）。
- 実装: `terraform/modules/network`（`for_each` は AZ ID がキー、CIDR は `cidrsubnet(vpc_cidr, 8, n)` で計算）。

## 検討した選択肢

### A. 2 層（public / private）

DB をアプリと同じ private サブネットに置く案。サブネットもルートテーブルも少なくて済むが、DB のサブネットにも NAT への `0.0.0.0/0` が付く。DB からの外向き通信を止めるのはセキュリティグループだけになり、設定ミスがあれば外に出られる経路が残る。

### B. 3 層（採用）

「DB はインターネットに出られない」を**経路そのもの**で保証できる。セキュリティグループと経路の二重の防御になり、VPC Reachability Analyzer で第三者にも示せる。サブネットとルートテーブルに追加料金はかからない。

## 結果・影響

- 検証: VPC Reachability Analyzer で、isolated-db の ENI → Internet Gateway が **Not reachable**（宛先へのルートなし）。対照として private-app の ENI → Internet Gateway は Reachable（NAT 経由）。結果は `docs/reports/step1/` に保存。
- RDS は外に出られないので、DB から外部へ接続する機能は使えない（今回は不要）。
- ALB と ECS タスクが同じ private-app にある。ネットワーク ACL は同じサブネット内の通信を評価しないので、Step 7 の NACL による障害注入ではこの 2 つの間は切れない。Step 7 で実測し、必要なら ALB 用の層を分ける（別 ADR）。
- `/24` で使える IP は 251 個（AWS が 5 個予約）。Fargate（awsvpc）は 1 タスクで ENI を 1 つ使い、ALB も ENI を使うが、2〜6 タスクの規模では十分。足りなくなったら `10.x.30.0/24` 以降の空きに層を足す。

## 出典

- CloudFront VPC origins の対応 AZ（東京は `apne1-az3` を除く）: https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-vpc-origins.html
- AZ ID: https://docs.aws.amazon.com/ram/latest/userguide/working-with-az-ids.html
