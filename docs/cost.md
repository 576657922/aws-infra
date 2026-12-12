# コスト（Step 8）

- 作成日: 2026-12-12
- 単価: AWS Price List API（東京 `ap-northeast-1`、2026-12-10 公開分。WAF は 2026-12-03 公開分）
- 実績: Cost Explorer（管理アカウントから取得、2026-12-01〜12-11 分）

## 1. 結論

| 質問 | 答え |
| :--- | :--- |
| このポートフォリオに実際いくら使ったか | **12 月 1〜11 日で $2.93**（税 $0.26 込み）。ほぼ全額が dev アカウント |
| dev を 1 時間動かすといくらか | **約 $0.16 / 時間**（prod 規格に上げると約 $0.26 / 時間） |
| prod 規格を 24 時間 × 1 か月動かすといくらか | **約 $191 / 月**（固定費のみ。通信量・ログ量に応じた従量分は別途、小規模なら $10 前後） |
| 本番で一番高くなるところ | **NAT Gateway 2 台で約 $98 / 月、全体の約半分** |
| どう下げるか | 時間課金のリソースを「使う時間だけ置く」。prod は NAT の置き方、RDS のリザーブド、Fargate Spot の混在で下げる（§5） |

「常駐層（state バケット、Route 53、ECR）だけ残し、環境は使うときだけ `apply` して終わったら `destroy`」という運用で、月予算 $30 に対して実績は 1 割程度に収まっている。

## 2. 実績（Cost Explorer）

### 2.1 サービス別（dev アカウント、2026-12-01〜12-11）

| サービス / 使用タイプ | 金額 | 使用量 | メモ |
| :--- | ---: | ---: | :--- |
| NAT Gateway（`NatGateway-Hours`） | $0.93 | 15 時間 | 最大の費目。時間単位で切り上げ課金 |
| Route 53 ホストゾーン | $0.50 | 1 個 | 常駐（`dev.chinnhouhou.com`）。月固定 |
| FIS（`ActionMinute`） | $0.50 | 5 分 | Step 7 の障害試験 |
| Reachability Analyzer | $0.30 | 3 回 | Step 1 の到達性検証（以後は `enable_reachability_check = false`） |
| 税 | $0.26 | — | |
| RDS（インスタンス + gp3） | $0.15 | 単一 AZ 2.7 時間 / Multi-AZ 1.2 時間 | 秒単位課金 |
| ALB | $0.12 | 5 時間 | LCU 分は $0.001 |
| WAF | $0.07 | 52,378 リクエスト | Web ACL とルールは時間按分 |
| Fargate（ARM） | $0.06 | 1.3 vCPU 時間 | 秒単位課金 |
| パブリック IPv4（NAT の EIP） | $0.03 | 5.8 時間 | |
| その他（S3、Secrets Manager、ECR、CloudWatch、CloudFront など） | $0.01 | — | CloudFront は無料利用枠内 |
| **合計** | **$2.93** | | 管理アカウント・prod アカウントはそれぞれ $0.001 未満 |

- 日別では Step 7 を実施した 12-11 が最大（$1.09、うち FIS $0.50）。それ以外の日は $0〜0.50。
- 12-12 の再試験（約 1 時間 10 分）はまだ Cost Explorer に反映されていない。見積りでは $0.4 前後。

### 2.2 タグ別に見られなかった件

計画では Cost Explorer を `Env` タグで分けて見る予定だったが、全額が「タグなし」で出た。`Env` などのユーザー定義タグは、Billing で**コスト配分タグとして有効化しないと Cost Explorer に出ない**（`list-cost-allocation-tags` で `Status = Inactive` だった）。

- 今回は dev と prod がアカウントで分かれているので、**連結アカウント別の集計がそのまま環境別の集計になる**。表 2.1 はこの方法で出した。
- 今後のために `terraform/bootstrap/management` に `aws_ce_cost_allocation_tag`（`Env`、`Project`、`Layer`）を追加した。有効化した時点以降の利用分から反映される（過去分が必要ならコンソールからバックフィルを申請する）。
- 1 アカウントに複数環境を同居させる現場では、タグの有効化を Step 0 でやっておかないと後から分けられない。

## 3. 見積り①: dev（実際の使い方）

構成: NAT 1 台、RDS `db.t4g.micro` 単一 AZ、Fargate ARM 0.25 vCPU / 0.5 GB × 2 タスク、内部 ALB、CloudFront + WAF、アラーム 13 本。

| 項目 | 単価 | 1 時間あたり |
| :--- | :--- | ---: |
| NAT Gateway 1 台 + EIP | $0.062 + $0.005 / 時間 | $0.0670 |
| ALB | $0.0243 / 時間 + LCU $0.008 | $0.0251 |
| Fargate ARM × 2 | vCPU $0.04045、GB $0.00442 / 時間 | $0.0246 |
| RDS `db.t4g.micro` 単一 AZ | $0.025 / 時間 | $0.0250 |
| RDS gp3 20 GB | $0.138 / GB 月 | $0.0038 |
| WAF（Web ACL + ルール 4 本） | $5 + $1 × 4 / 月（時間按分） | $0.0123 |
| CloudWatch アラーム 13 本 | $0.10 / 本 月 | $0.0018 |
| Secrets Manager 1 個 | $0.40 / 月 | $0.0005 |
| **合計** | | **約 $0.16** |

月額の想定（1 日 3 時間 × 月 20 日 = 60 時間）:

| 区分 | 月額 |
| :--- | ---: |
| 環境（$0.16 × 60 時間） | $9.6 |
| 常駐: Route 53 ホストゾーン | $0.50 |
| 常駐: ECR（約 0.24 GB）、state バケット | $0.05 未満 |
| **合計** | **約 $10** |

Step 7 のように prod 規格（NAT 2 台、Multi-AZ）で動かすと **約 $0.26 / 時間**、1 回 2 時間の試験で約 $0.5 + FIS 代。

## 4. 見積り②: prod 規格を 24 時間（730 時間）

構成: dev との違いは NAT 2 台（AZ ごと）、RDS Multi-AZ、タスクは平均 2.5 台（Auto Scaling 2〜6 台）。

| 項目 | 月額 | 割合 |
| :--- | ---: | ---: |
| NAT Gateway 2 台 + EIP 2 個 | $97.8 | 51% |
| RDS `db.t4g.micro` Multi-AZ | $36.5 | 19% |
| Fargate ARM（平均 2.5 タスク） | $22.5 | 12% |
| ALB | $18.3 | 10% |
| WAF | $9.0 | 5% |
| RDS gp3 20 GB（Multi-AZ） | $5.5 | 3% |
| アラーム 13 本、Secrets Manager、Route 53 | $2.2 | 1% |
| **固定費 小計** | **約 $191** | |
| 従量（仮定: 月 100 万リクエスト、転送 10 GB、ログ 3 GB） | 約 $5〜10 | |

従量の内訳（仮定値での目安）: WAF リクエスト $0.60 / 100 万、CloudWatch Logs 取り込み $0.76 / GB（東京）、Container Insights のメトリクス数ドル、CloudFront は無料利用枠（月 1 TB / 1,000 万リクエスト）内。

## 5. 本番で高くなるところ

1. **NAT Gateway**: AZ ごとに置くと台数分の時間料金。さらに処理データ $0.062 / GB がかかるので、ECR からのイメージ取得やログ送信が増えると効く（S3 Gateway Endpoint で ECR レイヤー分は回避済み）。
2. **RDS**: Multi-AZ で 2 倍。本番の負荷なら `db.t4g.micro`（2 vCPU / 1 GB）は小さく、`db.t4g.small` で $0.101 / 時間（Multi-AZ）、`db.t4g.medium` で $0.202 / 時間と上がる。T 系はバースト枠を使い切ると CPU クレジット（$0.075 / vCPU 時間）も発生する。
3. **Fargate**: Step 7 の負荷試験では 60 VU で 6 台までスケールした。ピーク時間が長いとそのまま比例して増える。
4. **ログとメトリクス**: CloudWatch Logs の取り込みは $0.76 / GB。WAF ログ、アプリログ、VPC フローログは量に比例する。保存期間（現在 7 日）を延ばすと保管料も増える。
5. **第 2 段階で追加するもの**: GuardDuty、Security Hub CSPM、Config、Inspector はアカウント数 × リージョン数で増える。無料試用期間は有効化した日から連続で減る。

## 6. 下げ方

### 6.1 NAT Gateway と Interface Endpoint の損益分岐

ADR-0003 の計算を prod に当てはめる。必要な Interface Endpoint は `ecr.api`、`ecr.dkr`、`logs`、`secretsmanager`、ECS Exec を使うなら `ssmmessages`。

| 構成（2 AZ） | 時間料金 | 処理データ |
| :--- | ---: | ---: |
| NAT 2 台 + EIP | $0.134 | $0.062 / GB |
| Interface Endpoint 4 種 × 2 AZ | $0.112 | $0.01 / GB |
| Interface Endpoint 5 種 × 2 AZ（ECS Exec あり） | $0.140 | $0.01 / GB |

- 4 種なら時間料金の時点で Endpoint のほうが安い。5 種でも差は $0.006 / 時間なので、AWS 向け通信が月 **約 84 GB** を超えると Endpoint のほうが安くなる（0.006 × 730 ÷ 0.052）。
- ただし Endpoint だけだと AWS 以外（外部 API、OS パッケージ取得）に出られない。アプリが外部に出ないと確定してから、NAT を外す案として検討する。
- dev は NAT 1 台（$0.067）なので Endpoint 8 個（$0.112）より安い。dev は今のままでよい。

### 6.2 Fargate

| 方法 | 効果 | 状況 |
| :--- | :--- | :--- |
| Graviton（ARM64） | 1 タスク時間 $0.0154 → $0.0123（**約 20% 減**） | 実装済み（`cpu_architecture = "ARM64"`、Step 3） |
| dev を Fargate Spot に | 割引率は変動（最大 70%）。dev 2 タスクで $0.025 → 約 $0.007 / 時間 | 未実装。サービスが `launch_type = "FARGATE"` 指定のため、`capacity_provider_strategy` に書き換える必要がある |
| prod は混在 | `base = 2` を FARGATE（オンデマンド）、それ以上を FARGATE_SPOT の重み付きで足す。最低台数は中断されず、スケールアウト分だけ安くなる | 未実装（prod 構築時） |
| Compute Savings Plans | Fargate にも効く。常時動かす分だけ契約する | prod 稼働後に検討 |

Fargate は全体の 12% なので、ここを削っても NAT ほどは効かない。

### 6.3 RDS

- prod を常時稼働させるなら **リザーブドインスタンス**（1 年・前払いなし）で `db.t4g.micro` Multi-AZ が $0.05 → $0.0393 / 時間（約 21% 減）。全額前払い $322 なら実質 $0.0368 / 時間（約 26% 減）。インスタンスサイズを決めてから買う。
- 延長サポートの課金を避けるため `engine_lifecycle_support = "open-source-rds-extended-support-disabled"` を設定済み（Step 2）。

### 6.4 運用で防ぐ

- **夜間の自動 destroy**: `destroy-dev.yml` が毎日 2:00 JST に `envs/dev` を削除する。消し忘れた場合の損失は「その夜の数時間（$1 前後）」に抑えられる。cron がなければ、週末放置で約 $10、1 か月放置で約 $117（月予算の約 4 倍）。
- **予算アラート**: 管理アカウントの Budgets（$30、80% / 100% / 予測 100%）と Cost Anomaly Detection（Step 0）。
- **課金の単位を知る**: NAT と ALB は 1 時間未満でも 1 時間分、RDS と Fargate は秒単位。`apply` と `destroy` を 1 時間内に何度も繰り返すと NAT 代がその回数分かかる。
- **試験系の従量課金**: Reachability Analyzer は 1 回 $0.10、FIS は 1 アクション 1 分あたり $0.10。必要なときだけ有効にする。

## 7. `destroy` 後の残留チェック

```
aws ec2 describe-nat-gateways --profile dev --region ap-northeast-1 --filter Name=state,Values=available --query 'NatGateways[].NatGatewayId'
aws rds describe-db-instances --profile dev --region ap-northeast-1 --query 'DBInstances[].DBInstanceIdentifier'
aws elbv2 describe-load-balancers --profile dev --region ap-northeast-1 --query 'LoadBalancers[].LoadBalancerName'
aws ec2 describe-addresses --profile dev --region ap-northeast-1 --query 'Addresses[].PublicIp'
aws rds describe-db-snapshots --profile dev --region ap-northeast-1 --snapshot-type manual --query 'DBSnapshots[].DBSnapshotIdentifier'
```

2026-12-12 時点ですべて空（ECR のイメージ 4 つ、約 0.24 GB だけが残っている。月 $0.03 未満）。

## 8. 未対応・今後

- AWS Pricing Calculator での見積り（共有リンク）は未作成。本書の単価は Price List API から直接取った値で、Calculator と同じ元データ。
- Cost Explorer のコンソール画面のスクリーンショットは未取得。数値は CLI（`get-cost-and-usage`）で取得した。
- コスト配分タグは有効化した日以降の分から反映される。次回 Cost Explorer を見るときは `Env` で分けて見る。
