# ADR-0009: 監視はリクエスト経路に沿った 4 層アラームとし、2 リージョンの SNS を Amazon Q Developer 経由で Slack に通知する

- ステータス: 採用
- 日付: 2026-12-10
- 関連: Step 6、[ADR-0007 CloudFront + VPC Origins](0007-edge-cloudfront-vpc-origins-no-public-alb.md)、[監視設計書](../operations/監視設計.md)、[ランブック](../operations/runbook/README.md)

## 背景

Step 5 までで、環境の構築とリリースは自動化できた。一方で、障害が起きても誰も気付けない状態だった。要件は次のとおり。

- 障害が起きたとき、**どの層（入口 / ALB / ECS / RDS）で起きたか** がすぐ分かること
- 全タスク停止のように **メトリクス自体が出なくなる障害** でも、確実に通知されること
- 逆に、夜間にリクエストがないだけで鳴るような **誤報** は出さないこと
- CloudFront のメトリクスは `us-east-1` にしか出ないため、**リージョンをまたいだ通知** を漏れなく届けること
- 毎日 `destroy` する dev 環境で、追加の固定費をほぼ発生させないこと
- Phase 2（Step 12）の ECS ネイティブ Blue/Green でも、そのままロールバック条件に使えること

## 料金（2026-12 時点）

| リソース | 単価目安 | 本構成での扱い |
| :--- | :--- | :--- |
| CloudWatch 標準アラーム | 10 本まで無料、超過分 約 \$0.10/本・月 | 12 本（超過 2 本）。dev は日次 `destroy` で実費はほぼ 0 |
| CloudWatch Dashboard | 3 枚まで無料 | 1 枚 |
| Amazon Q Developer in chat applications | 追加料金なし | SNS の通知料金のみ（ごく少額） |
| ECS Container Insights（標準） | `RunningTaskCount` などは無料、その他は従量 | Enhanced は使わない |
| KMS CMK（SNS 暗号化用） | 約 \$1/本・月 + 削除待ち 7 日 | dev では作らない（下記「決定 4」） |

## 決定

1. **リクエスト経路に沿った 4 層・12 本のアラーム（`terraform/modules/monitoring/alarms.tf`）**
   - 入口（`us-east-1`）: CloudFront `5xxErrorRate`（ディメンションに `Region = Global` が必須）
   - ALB（東京）: `HTTPCode_ELB_5XX_Count` と `HTTPCode_Target_5XX_Count` を分けて監視、`TargetResponseTime` は `extended_statistic = "p99"`、`UnHealthyHostCount`、`HealthyHostCount < 1`
   - ECS（東京）: CPU / メモリ、Container Insights の `DesiredTaskCount - FILL(RunningTaskCount, 0) > 0`（Metric Math、3 分継続）
   - RDS（東京）: CPU / `FreeStorageSpace` / `DatabaseConnections`
2. **欠損データの扱いを 2 種類に分ける**
   - `HealthyHostCount < 1` だけ `treat_missing_data = "breaching"`。全タスク停止でデータポイントが出なくなっても `INSUFFICIENT_DATA` にならず、`ALARM` になる。
   - 残り 11 本は `notBreaching`。リクエストがないとデータが出ないエラー系・レイテンシ系で、誤報を出さないため。
3. **2 リージョンの SNS トピックを 1 つの Slack チャネルにまとめる（`sns_chatbot.tf`）**
   - 東京の `pf-<env>-alerts` と `us-east-1` の `pf-<env>-alerts-us-east-1` を作成し、`aws_chatbot_slack_channel_configuration` の `sns_topic_arns` に **両方** を登録する。
   - SNS トピックポリシーで `cloudwatch.amazonaws.com` の `sns:Publish` を `aws:SourceAccount` / `aws:SourceArn` で自アカウント・自リージョンのアラームに限定する（Confused Deputy 対策）。
   - チャネルの `guardrail_policy_arns` に `CloudWatchReadOnlyAccess` を明示する。未指定だと AWS の既定で `AdministratorAccess` になり、Slack から AWS を変更操作できてしまうため。
   - Slack の Workspace ID / Channel ID は任意変数とし、Git 管理外の `terraform.tfvars` に置く。未設定でも SNS とアラームは作られるため、CI の `plan` は Secrets なしで通る。
4. **dev の SNS は暗号化しない**
   - CloudWatch アラームは AWS マネージドキー（`alias/aws/sns`）で暗号化された SNS に Publish できない。暗号化するには CMK が必要。
   - dev は毎日 `destroy` するため、2 リージョン分の CMK を作ると削除待ち（7 日）の課金が積み上がる。そこで dev は暗号化せず、`.trivyignore.yaml` で `modules/monitoring/sns_chatbot.tf` に限定して `AVD-AWS-0095` を理由付きで除外する。prod では `global/prod` の常駐 CMK を使う。
5. **ALB の 5xx アラームは `LoadBalancer` ディメンションのみで作る**
   - ターゲットグループ単位にすると、Step 12 の Blue/Green でターゲットグループが入れ替わったときに監視対象から外れる。ALB 単位なら、そのまま自動ロールバックの条件に使える。
6. **ダッシュボードとログ調査クエリもコードで管理する（`dashboard_logs.tf`）**
   - ダッシュボードは東京に 1 枚作り、1 段目だけ `region = "us-east-1"` で CloudFront を表示する。上から CloudFront → ALB → ECS → RDS の順に並べる。
   - Logs Insights のクエリを 3 本保存する（アプリの 5xx / エラー、`/db` の遅いリクエスト、WAF の BLOCK 明細。WAF 用は `us-east-1`）。

## 理由

1. **障害箇所の特定が速い**: どの層のアラームが先に鳴ったかで、調査を始める場所が決まる。ALB の 5xx を 2 つに分けたことで、「ALB の後ろにタスクがない（503）」のか「アプリのエラー（500）」のかを最初の 1 分で切り分けられる。
2. **サイレント障害と誤報の両方を防げる**: 欠損データの扱いをアラームごとに決めたことで、「全部止まったのに鳴らない」と「何も起きていないのに鳴る」の両方を避けられる。Step 6 の検証で、全タスク停止時に Slack に `treated as [Breaching]` と表示され、設計どおり発報したことを確認した。
3. **運用の手間がない**: Lambda で Slack に転送する場合、コード、Webhook URL の管理、リトライ処理を自分で持つ必要がある。Amazon Q Developer はフルマネージドで追加料金もない。
4. **CI を Secrets なしのまま維持できる**: Slack の ID を任意変数にしたことで、公開リポジトリの Secrets 0 件（ADR-0008）を崩さずに済む。

## 検討した選択肢

- **A. 2 リージョンの SNS → Amazon Q Developer → Slack**（採用）
- **B. SNS → Lambda → Slack Incoming Webhook**: 通知の見た目は自由に作れるが、Lambda のコード、Webhook URL の秘匿、リトライを自分で管理する必要があり、個人規模では割に合わない。
- **C. SNS → メール通知のみ**: 最も簡単だが、チームで状況を共有しにくい。Phase 2 の自動修復通知や Step 12 のロールバック通知も Slack に集約したいため不採用。
- **D. 全アラームを `breaching` にする**: 全停止は確実に拾えるが、夜間にリクエストがないだけでエラー系アラームが鳴り続ける。
- **E. 全アラームを `notBreaching`（または既定の `missing`）にする**: 誤報は出ないが、全タスク停止時に `HealthyHostCount` が `INSUFFICIENT_DATA` になり、通知されない。

## 再検討する条件

- 検知時間（MTTD）の目標が厳しくなった場合（例: 3 分以内）。評価期間や `datapoints_to_alarm` を短くするが、その分誤報が増える。
- 外形監視が必要になった場合。CloudWatch Synthetics（Canary）を入れれば、リクエストがない時間帯でもエンドツーエンドの死活を確認できる（有料）。
- アラームの本数が増え、通知が多すぎるようになった場合。複合アラーム（Composite Alarm）で親子関係を作り、通知をまとめる。
- prod を常時稼働させる段階で、`global/prod` の CMK で SNS を暗号化する。

## 結果・影響

- Step 6 の実機検証（証跡: `docs/reports/step6/`）
  - `desired_count = 0` の障害注入から、`HTTPCode_ELB_5XX_Count` が **4 分 48 秒**、CloudFront `5xxErrorRate`（`us-east-1`）が **6 分 27 秒**、`HealthyHostCount < 1`（`breaching`）が **9 分 46 秒** で `ALARM` になった。
  - 東京と `us-east-1` の両方のアラームが Slack に届き、2 リージョン構成の通知経路を確認した。
  - 意図的にタスクを起動失敗させる検証では、`RunningTaskCount < DesiredTaskCount` のアラームは発報しなかった。原因は未解明で、Step 7 で再検証する（`docs/journal.md` 参照）。なお、環境の初回構築時には同アラームが `ALARM → OK` と遷移したことを Slack で確認している。

## 出典

- Amazon CloudWatch: アラームの欠損データの扱い: https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/AlarmThatSendsEmail.html#alarms-and-missing-data
- Amazon CloudFront: CloudWatch メトリクス（us-east-1）: https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/monitoring-using-cloudwatch.html
- AWS Chatbot の名称変更（Amazon Q Developer in chat applications）: https://aws.amazon.com/about-aws/whats-new/2025/02/aws-chatbot-named-amazon-q-developer
- Terraform: `aws_chatbot_slack_channel_configuration`: https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/chatbot_slack_channel_configuration
