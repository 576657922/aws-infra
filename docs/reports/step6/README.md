# Step 6 検証報告: 監視と運用設計

- 実施日: 2026-12-10
- 対象環境: `envs/dev`（dev アカウント `663442447240`、東京 + `us-east-1`）
- 関連: [ADR-0009](../../adr/0009-monitoring-dual-region-alarms-and-chat-notification.md)、[監視設計書](../../operations/監視設計.md)、[ランブック](../../operations/runbook/README.md)

---

## 1. 目的

1. 4 層・12 本のアラームが、平常時に全て `OK` になること（ディメンションの設定ミスがないこと）
2. 全タスク停止（`desired_count = 0`）で、`HealthyHostCount < 1`（`breaching`）が発報すること
3. 東京と `us-east-1` の両方のアラームが、Amazon Q Developer 経由で Slack に届くこと
4. ランブックの手順で原因を特定できること、および障害から通知までの時間（検知時間）を記録すること
5. （追加）タスクの起動失敗で `RunningTaskCount < DesiredTaskCount` が発報すること

## 2. 手順と結果

### 2.1 構築と平常状態の確認

- `terraform plan`: Slack 未設定で `87 to add`、Slack の ID を設定後に `90 to add`
- `terraform apply` 後、`/health` と `/db` が `200`（`X-Cache: Miss from cloudfront`）
- `describe-alarms`: 東京 11 本と `us-east-1` 1 本の **計 12 本が全て `OK`**

### 2.2 全タスク停止（`desired_count = 0`）

5 秒ごとに `https://dev.chinnhouhou.com/health` へリクエストを送りながら、障害を注入した。

| 時刻（JST） | 経過 | 出来事 |
| :--- | :--- | :--- |
| 16:49:47 | 0:00 | `aws ecs update-service --desired-count 0` を実行 |
| 16:50:24 | +0:37 | 最初の計測で、すでに `503`（以降 30 回連続 `503`） |
| 16:54:35 | +4:48 | `pf-dev-alb-elb-5xx`（`HTTPCode_ELB_5XX_Count`）が `ALARM` |
| 16:56:14 | +6:27 | `pf-dev-cf-5xx-rate`（`us-east-1`）が `ALARM` |
| 16:59:33 | +9:46 | `pf-dev-alb-healthy-hosts-low`（`breaching`）が `ALARM` |

ランブック [04](../../operations/runbook/04-alb-unhealthy-or-zero-hosts.md) の「初動確認」に沿って `describe-services` を実行し、`desired: 0` とイベント `deregistered 2 targets` / `has stopped 2 running tasks` から、原因が `desiredCount = 0` であることを特定した。

### 2.3 タスクの起動失敗（追加検証）

- 存在しないイメージタグを指定したタスク定義 `pf-dev-app:4` を登録し、`desired_count = 2` で更新した。
- イベントには `CannotPullContainerError` が繰り返し出たが、`describe-services` は `running: 2` を返し、アラームは `OK` のままだった。
- **結果: 未達成（原因未解明）**。詳細は `docs/journal.md` に記録し、Step 7 で再検証する。
- なお、環境の初回構築時に同アラームが `ALARM → OK`（16:39:44 JST）と遷移したことを Slack で確認しており、Metric Math の式自体は動作している。

## 3. 目標と実測の比較

| 項目 | 目標 | 実測 | 判定 |
| :--- | :--- | :--- | :--- |
| 平常時のアラーム状態 | 12 本全て `OK` | 12 本全て `OK` | ✅ |
| 全停止の検知（`HealthyHostCount < 1`） | `ALARM` になる | 9 分 46 秒で `ALARM` | ✅ |
| 全停止の検知（ALB 5xx、リクエストあり） | `ALARM` になる | 4 分 48 秒で `ALARM` | ✅ |
| `us-east-1` からの Slack 通知 | 届く | 届いた | ✅ |
| ランブックでの原因特定 | できる | `describe-services` で特定 | ✅ |
| 起動失敗の検知（`RunningTaskCount < DesiredTaskCount`） | `ALARM` になる | 発報せず | ❌（要再検証） |

## 4. 証跡

| ファイル | 内容 |
| :--- | :--- |
| `cloudwatch-alarms-tokyo.png` | 東京リージョンのアラーム一覧。`healthy-hosts-low` と `elb-5xx` が「アラーム状態」 |
| `dashboard-overview.png` | ダッシュボード。CloudFront → ALB → ECS の順に、5xx の急増と `HealthyHostCount` の途切れが見える |
| `slack-healthy-hosts-breaching.png` | Slack のカード。`missing datapoints were treated as [Breaching]` の表示（初回構築時 16:34 JST の通知。状態変化はスレッドに追記される） |
| `slack-dual-region-alarms.jpg` | Slack のカード。東京（`ecs-running-below-desired`、Metric Math の `m1` / `m2`）と `us-east-1`（`cf-5xx-rate`）の両方が届いている |
| `q-developer-slack-channel.png` | Amazon Q Developer のチャネル設定。ガードレール 1 件、SNS トピック 2 件が紐づいている |
| `logs-insights-saved-queries.png` | Logs Insights（ログ分析）の保存クエリ `pf-dev/app-5xx-and-errors`・`pf-dev/app-slow-db-requests` |

## 5. 発見した問題と改善

1. **欠損データ型のアラームは検知が遅い**: `HealthyHostCount` は 5xx 系より約 5 分遅かった。リクエストがある時間帯は 5xx 系で、ない時間帯は `HealthyHostCount` で検知する、という役割分担として記録した。目標検知時間を決めたら、評価期間を見直す。
2. **構築直後にアラームが鳴る**: タスクが起動するまでの数分間は、ターゲット 0 台の状態になるため。Step 12 ではデプロイ前に関連アラームが `OK` であることを確認する。
3. **起動失敗の検証が未完了**: 環境を消す前に `deployments` 配列を取得しておくべきだった。Step 7 で再検証する。

## 6. 後片付け

- `terraform destroy`: `Resources: 90 destroyed`
- `describe-alarms`（東京・`us-east-1`）: どちらも `[]`
- Slack Workspace の連携（`aws-infra-ops`）は残す（Step 7 / Step 11 で再利用）
