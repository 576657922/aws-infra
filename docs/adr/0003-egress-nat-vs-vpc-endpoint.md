# ADR-0003: 外向き通信は NAT Gateway + S3 Gateway Endpoint にする（Interface Endpoint は今は使わない）

- ステータス: 採用
- 日付: 2026-12-04
- 関連: Step 1、[ADR-0002 ネットワーク 3 層](0002-network-tiers.md)

## 背景

private-app の ECS タスクは、次の AWS サービスへ外向きに通信する。

- ECR（イメージ取得。API は `ecr.api` と `ecr.dkr`、レイヤー本体は S3 から）
- CloudWatch Logs（`awslogs` ログドライバー）
- Secrets Manager（RDS のマスターパスワード）
- ECS Exec を使うときは `ssmmessages`

出口は 2 通り。NAT Gateway からパブリックエンドポイントへ出るか、VPC Endpoint（Gateway 型 / Interface 型）でプライベートにつなぐか。

## 料金（東京 ap-northeast-1、AWS Price List 2026-12-03 時点）

| 項目 | 単価 |
| :--- | :--- |
| NAT Gateway | $0.062 / 時間 + $0.062 / GB（処理データ） |
| パブリック IPv4（NAT の Elastic IP） | $0.005 / 時間 |
| Interface Endpoint | $0.014 / 時間（エンドポイント 1 個 × AZ 1 つごと）+ $0.01 / GB |
| S3 Gateway Endpoint | 無料 |

常時稼働（730 時間）で比べると:

| 構成 | 時間料金 | 月額 |
| :--- | ---: | ---: |
| NAT 1 台（dev） | $0.067 | 約 $48.9 |
| NAT 2 台（prod、AZ ごと） | $0.134 | 約 $97.8 |
| Interface Endpoint 4 種（ecr.api、ecr.dkr、logs、secretsmanager）× 2 AZ | $0.112 | 約 $81.8 |
| 上記 + ssmmessages（ECS Exec）× 2 AZ | $0.140 | 約 $102.2 |

## 決定

- **dev**: NAT Gateway 1 台（`apne1-az1` の public）。`apne1-az4` の private-app も同じ NAT を使う（`nat_gateway_count = 1`）。
- **prod**: AZ ごとに 1 台（`nat_gateway_count = 2`）。片方の AZ が落ちても、残った AZ のタスクは自分の AZ の NAT で外に出られる。
- **S3 Gateway Endpoint** を private-app のルートテーブルに付ける。無料で、ECR のレイヤー取得（S3）が NAT の処理料金にかからなくなる。
- **Interface Endpoint は今は作らない。**

## 理由

1. dev は毎日 `destroy` するので、時間料金は使った時間分だけ（1 日 3 時間なら NAT は月 6 ドル前後）。同じ使い方でも、Interface Endpoint の時間料金は NAT 1 台の約 1.7 倍（$0.112 対 $0.067）。
2. 処理データ単価は Interface Endpoint のほうが $0.052/GB 安い。dev 構成で Interface Endpoint が安くなるのは、NAT を通る AWS サービス向けデータが月 **約 630 GB** を超えたとき（(0.112 − 0.067) × 730 ÷ 0.052 ≈ 632）。個人の検証環境ではそこまで行かない。
3. Interface Endpoint だけでは AWS 以外（外部 API など）に出られない。必要になれば結局 NAT もいる。
4. 「DB は外に出られない」は ADR-0002 の経路設計で守っていて、Interface Endpoint を使わなくても崩れない。

## 検討した選択肢

- **A. NAT Gateway + S3 Gateway Endpoint**（採用）
- **B. Interface Endpoint のみ（NAT なし）**: dev では割高。AWS 以外へ出られない。
- **C. NAT と Interface Endpoint の併用**: 両方の時間料金がかかる。通信量が多いときの最適化なので今は不要。
- **D. Regional NAT Gateway**（2025 年 11 月提供開始、Terraform では `aws_nat_gateway` の `availability_mode = "regional"`）: public サブネットがいらず、ワークロードのある AZ に自動で広がる。単価は通常の NAT と同じで、課金は展開している AZ ごと。dev はタスクが 2 AZ にあるので 2 台分の課金になり、今の 1 台方式より高い。prod では AZ ごとの NAT と料金が同等なので、Step 7 の AZ 障害試験のあとで乗り換えを検討する。新しい AZ への展開に最大 60 分かかる点に注意。
- **E. NAT インスタンス（EC2）**: 安いが、パッチ適用・冗長化・スケールを自分で面倒を見る必要がある。マネージドサービスで可用性を確保するという作品集の方針に合わない。

## 再検討する条件

- NAT を通る AWS サービス向けデータが月 600 GB を超えそうなとき（Cost Explorer の `NatGateway-Bytes` で確認）
- prod の外向き通信が AWS サービスだけだと確定したとき。NAT 2 台（$0.134/時間）と Interface Endpoint 8 個（$0.112/時間）は同程度なので、NAT をなくしてインターネットへの出口をゼロにする案を比べる
- セキュリティ要件で「インターネットへの出口なし」を求められたとき

## 結果・影響

- dev では `apne1-az1` が落ちると、`apne1-az4` のタスクも外に出られない（dev なので許容）。AZ をまたぐ通信は 1 GB あたり往復それぞれ $0.01 かかるが、量が少ないので無視できる。
- NAT の時間料金は `destroy` で止まる。作業後に `aws ec2 describe-nat-gateways` で残っていないことを確認する（Step 1 の手順に入れた）。
- Step 3 で ECS を載せたら、NAT Gateway の CloudWatch メトリクス（`BytesOutToDestination`）で実際の通信量を見て、この ADR の前提が合っているか確かめる。

## 出典

- 単価: AWS Price List API（AmazonEC2 / AmazonVPC、ap-northeast-1、2026-12-03 公開分）、https://aws.amazon.com/vpc/pricing/ 、https://aws.amazon.com/privatelink/pricing/
- Regional NAT Gateway: https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateways-regional.html
- Fargate から ECR を使うときに必要なエンドポイント: https://docs.aws.amazon.com/AmazonECR/latest/userguide/vpc-endpoints.html
