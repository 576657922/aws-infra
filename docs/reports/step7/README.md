# 試験成績書（負荷試験・障害試験・リストア試験）

| 項目 | 内容 |
| :--- | :--- |
| 文書番号 | PF-TST-001 |
| 版数 | 1.1 |
| 作成者 | 陳 方方 |
| 関連文書 | [PF-DES-001 基本設計書](../../design/01_基本設計書.md)、[PF-DES-002 パラメータシート](../../design/02_パラメータシート.md) |

| 版数 | 改訂日 | 改訂内容 |
| :--- | :--- | :--- |
| 1.0 | 2026-12-11 | 初版（負荷試験、障害試験 3 種、PITR リストア試験） |
| 1.1 | 2026-12-12 | 改修後の再試験（負荷試験、RDS フェイルオーバー）を追記 |

- 実施日: 2026-12-11（16:02 構築 → 17:0x destroy）
- 再試験: 2026-12-12（16:19 構築 → 17:28 destroy 完了、改修後の負荷試験と RDS フェイルオーバー）
- 対象環境: `envs/dev` を prod 相当の設定で一時構築（`db_multi_az = true`、`nat_gateway_count = 2`、`waf_rate_limit = 100000`）
- ツール: k6（[`loadtest/`](../../../loadtest/)）、AWS FIS（[`modules/fis`](../../../terraform/modules/fis/)）、CloudWatch、ECS Exec

## 目標と実測のまとめ

判定: ○ = 目標達成、△ = 目標をわずかに超過または一部未達、× = 未達（改修対象）

| 試験 | 項目 | 目標 | 実測 | 判定 | 報告書 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 負荷試験 | `GET /db` p95 / エラー率 | < 800 ms / < 1% | 752 ms / 0.01% | ○ | [01](01-負荷試験.md) |
| 負荷試験（再試験 12-12） | ALB 502 / `GET /db` p95 / エラー率 | 502 0 件 / < 800 ms / < 1% | **0 件** / 82 ms / 0%（29,601 件中 0 件） | ○ | [01](01-負荷試験.md) §5.2 |
| 負荷試験 | スケールアウト | 高負荷中に完了 | 負荷終了後に完了（約 5 分遅れ） | × | [01](01-負荷試験.md) |
| ECS タスク停止 | 実測復旧時間（2 台 healthy） | 1 分以内 | 71 秒 | △ | [02](02-障害試験-ECSタスク停止.md) |
| ECS タスク停止 | 利用者影響 | ほぼゼロ | 停止起因の失敗は確認されず | ○ | [02](02-障害試験-ECSタスク停止.md) |
| AZ 分断 | 利用者影響の時間 | 1 分以内 | 約 54 秒（その後は自動で回避） | ○ | [03](03-障害試験-AZ分断.md) |
| AZ 分断 | 検知 / 停止条件 | 5 分以内 / 作動 | 4 分 30 秒 / 作動せず | △ | [03](03-障害試験-AZ分断.md) |
| RDS フェイルオーバー | 実測復旧時間 | 2 分以内 | 98 秒（タスク入れ替えで復旧） | ○ | [04](04-障害試験-RDSフェイルオーバー.md) |
| RDS フェイルオーバー | 影響範囲 / 自動再接続 | `/db` のみ / 自動 | **`/health` を含む全面停止 / 自動復旧せず** | × | [04](04-障害試験-RDSフェイルオーバー.md) |
| RDS フェイルオーバー | 検知 | 5 分以内 | 5xx 0 件、`unhealthy-hosts` は復旧の 3 分後 | × | [04](04-障害試験-RDSフェイルオーバー.md) |
| RDS フェイルオーバー（再試験 12-12） | 影響範囲 / 自動再接続 | `/db` のみ / 自動 | **`/health` 失敗 0 件、`/db` は約 11 秒間 `500` 78 件 / タスク入れ替えなし** | ○ | [04](04-障害試験-RDSフェイルオーバー.md) §7 |
| RDS フェイルオーバー（再試験 12-12） | ALB での計数 / 検知 | 5xx に記録 / — | ターゲット 5xx 78 件 / アラームは発報せず（1 分だけのため） | ○ / — | [04](04-障害試験-RDSフェイルオーバー.md) §7.6 |
| PITR リストア | 実測復旧時間 / 復元時点の遅れ | 30 分 / 5 分以内 | 11 分 42 秒 / 11 分 36 秒 | ○ / × | [05](05-リストア試験-PITR.md) |
| PITR リストア | データ整合性 | 欠けなし | 7,885 行が完全一致 | ○ | [05](05-リストア試験-PITR.md) |

## 主な発見（優先順）

1. **DB フェイルオーバーでアプリのスレッドが全て止まり、DB を見ない `/health` まで止まった**。クエリにタイムアウトがないことが原因（推定）。→ `statement_timeout` / TCP keepalive の設定と再試験（[04](04-障害試験-RDSフェイルオーバー.md) §5.1）
   - **改修済み（`115ef06`）・再試験済み（12-12）**: `/health` の失敗 0 件、`/db` は約 11 秒間の `500` 78 件だけで、タスクの入れ替えも起きなかった。ただし `/health` が最大 4.4 秒遅れた（[04](04-障害試験-RDSフェイルオーバー.md) §7）
2. **全面停止でも 5xx が出ない**。「応答がない」障害を、5xx 系のアラームでは検知できない。→ 外形監視の追加（[04](04-障害試験-RDSフェイルオーバー.md) §5.2）
3. **AZ 分断で「healthy に見えるが使えないタスク」が残る**。ALB とタスクが同じサブネットにあることが原因。→ ADR で ALB サブネットの分離かヘルスチェックの深さを決める（[03](03-障害試験-AZ分断.md) §6）
4. **低負荷時にも ALB 502 が散発する**。gunicorn の keep-alive が ALB のアイドルタイムアウトより短いため（推定）。→ `--keep-alive 75`（[01](01-負荷試験.md) §5.2）
   - **改修済み（`115ef06`）・再試験済み（12-12）**: 同じ負荷で ALB 502 は 0 件。60 VU の p95 も約 800 ms → 93 ms に下がった（理由は推定）
5. **スケールアウトが短時間の負荷上昇に間に合わない**（[01](01-負荷試験.md) §5.1）
6. **PITR では 5 分以内の時点に戻せるとは限らない**（実測の遅れは 7 分 45 秒〜11 分 36 秒。[05](05-リストア試験-PITR.md) §6）

## Slack 通知の到達確認

CloudWatch アラーム → SNS → AWS Chatbot（Amazon Q）→ Slack `#aws-alerts-dev`（ワークスペース `aws-infra-ops`）の経路で、当日届いた通知は 15:50〜16:51 JST の **19 件**だった。内訳は、`ALARM` 4 件、その `OK` 4 件、構築直後（15:50〜16:04）の初期 `OK` 11 件（`alb-target-5xx`、`alb-latency-p99`、`alb-elb-5xx`、`alb-unhealthy-hosts`、`cf-5xx-rate`、`rds-cpu-high`、`ecs-memory-high`、`ecs-running-below-desired`、`rds-free-storage-low`、`ecs-cpu-high`、`rds-connections-high`）。

| # | アラーム | 状態 | CloudWatch 状態変化（JST） | Slack 到達（JST） | 遅延 | 対応する試験 | Slack | スクリーンショット |
| :--- | :--- | :--- | :--- | :--- | ---: | :--- | :--- | :--- |
| 1 | `pf-dev-alb-healthy-hosts-low` | `ALARM`（データなしを breaching 扱い） | 記録なし※ | 15:50:15 | — | 環境構築中（試験ではない） | [ALARM](https://aws-infra-ops.slack.com/archives/C0CR2MQKTCM/p1796971815257119) | [slack-build-alarm.png](slack-build-alarm.png) |
| | | `OK` | 16:06:11.230 | 16:06:15 | 約 4.2 秒 | | [OK](https://aws-infra-ops.slack.com/archives/C0CR2MQKTCM/p1796972775422059) | [slack-build-ok.png](slack-build-ok.png) |
| 2 | `pf-dev-ecs-cpu-high` | `ALARM`（87.84%、87.79%、83.98%） | 16:20:55.869 | 16:21:00 | 約 4.5 秒 | 負荷試験の 60 VU（[01](01-負荷試験.md) §4.3） | [ALARM](https://aws-infra-ops.slack.com/archives/C0CR2MQKTCM/p1796973660370479) | [slack-loadtest-alarm.png](slack-loadtest-alarm.png) |
| | | `OK` | 16:23:55.876 | 16:24:00 | 約 4.4 秒 | | [OK](https://aws-infra-ops.slack.com/archives/C0CR2MQKTCM/p1796973840315089) | [slack-loadtest-ok.png](slack-loadtest-ok.png) |
| 3 | `pf-dev-alb-unhealthy-hosts` | `ALARM`（07:33 / 07:34 UTC 各 1.0） | 16:37:36.762 | 16:37:40 | 約 4.2 秒 | 実験 3: AZ 分断（[03](03-障害試験-AZ分断.md) §3.3） | [ALARM](https://aws-infra-ops.slack.com/archives/C0CR2MQKTCM/p1796974660935399) | [slack-exp3-alarm.png](slack-exp3-alarm.png) |
| | | `OK` | 16:41:36.761 | 16:41:41 | 約 4.4 秒 | | [OK](https://aws-infra-ops.slack.com/archives/C0CR2MQKTCM/p1796974901173689) | [slack-exp3-ok.png](slack-exp3-ok.png) |
| 4 | `pf-dev-alb-unhealthy-hosts` | `ALARM`（07:46 UTC 1.0、07:47 UTC 2.0） | 16:50:36.763 | 16:50:41 | 約 5.0 秒 | 実験 2: RDS フェイルオーバー（[04](04-障害試験-RDSフェイルオーバー.md) §3.4） | [ALARM](https://aws-infra-ops.slack.com/archives/C0CR2MQKTCM/p1796975441756269) | [slack-exp2-alarm.png](slack-exp2-alarm.png) |
| | | `OK` | 16:51:36.759 | 16:51:41 | 約 4.3 秒 | | [OK](https://aws-infra-ops.slack.com/archives/C0CR2MQKTCM/p1796975501038689) | [slack-exp2-ok.png](slack-exp2-ok.png) |

※ [`evidence/alarm-history-tokyo.txt`](evidence/alarm-history-tokyo.txt) は 16:03 以降の記録のみで、15:50 の `ALARM` は含まれていない（構築直後の初期 `OK` も一部しか含まれていない）。

- **通知経路は正常に動いた**。CloudWatch の状態変化から Slack に届くまでの遅延は、6 件すべて約 4〜5 秒だった。
- **実験 1（ECS タスク停止、16:26）では通知が 1 件もなかった**。目標の「1 台停止では人を起こさない」どおり。
- **実験 2 の全面停止（約 77 秒）の間には通知が届かず**、最初の通知はサービスが戻ってから約 3 分後だった。検知の課題は通知経路ではなくアラームの設計にある（主な発見 2）。
- スクリーンショットは追加済み（表の「スクリーンショット」列。各メッセージを Slack のスレッド表示で開いて撮影、2026-12-12）。

## 試験条件の注記

実行スクリプトの不具合で、k6 の probe が想定より長く動き続けた。そのため、実験 3 の前半と実験 2 の前半は probe 2 本分（20 rps）の負荷になっている。詳細は各報告書の注記を参照。

## 証跡

- グラフ: `loadtest-*.png`、`exp1-*.png`、`exp2-*.png`、`exp3-*.png`、再試験の `retest-*.png`（CloudWatch `get-metric-widget-image` で出力）
- Slack 通知: `#aws-alerts-dev` のメッセージ永久リンク（上の「Slack 通知の到達確認」）。スクリーンショット `slack-*.png`（追加済み）
- [`evidence/`](evidence/): アラーム履歴、RDS / ECS イベント、FIS 実験結果、5 秒ごとの状態記録、フェイルオーバー時のアプリログ。再試験（12-12）の証跡は `retest-*`
- k6 の生データ（CSV）は `loadtest/results/`（Git 管理外）
