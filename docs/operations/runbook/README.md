# 運用ランブック（Runbook）一覧

障害アラーム発報時に、**深夜に起こされた担当者でも迷わず「初動確認 → 切り分け → 復旧・ロールバック」まで完遂できる**ことを目的としたアラーム別対応手順書。

全体のしきい値・欠損データ設計・通知経路は [監視設計書](../監視設計.md) を参照。

---

## 1. アラーム別ランブック索引

| 層 | 対象アラーム | 重要度 | ランブック |
| :--- | :--- | :--- | :--- |
| 入口 | `pf-<env>-cf-5xx-rate` | **Critical** | [01-cloudfront-5xx.md](01-cloudfront-5xx.md) |
| ALB | `pf-<env>-alb-elb-5xx` / `pf-<env>-alb-target-5xx` | **Critical** | [02-alb-5xx.md](02-alb-5xx.md) |
| ALB | `pf-<env>-alb-latency-p99` | Warning | [03-alb-latency-p99.md](03-alb-latency-p99.md) |
| ALB | `pf-<env>-alb-healthy-hosts-low` / `pf-<env>-alb-unhealthy-hosts` | **Critical** / Warning | [04-alb-unhealthy-or-zero-hosts.md](04-alb-unhealthy-or-zero-hosts.md) |
| ECS | `pf-<env>-ecs-cpu-high` / `pf-<env>-ecs-memory-high` | Warning | [05-ecs-resource-high.md](05-ecs-resource-high.md) |
| ECS | `pf-<env>-ecs-running-below-desired` | **Critical** | [06-ecs-task-shortfall.md](06-ecs-task-shortfall.md) |
| RDS | `pf-<env>-rds-cpu-high` / `pf-<env>-rds-free-storage-low` / `pf-<env>-rds-connections-high` | **Critical** / Warning | [07-rds-resource-and-connections.md](07-rds-resource-and-connections.md) |

---

## 2. HTTP ステータスコード別 切り分け早見表（初動 1 分）

| HTTP コード | 返却主体 | 関連メトリクス | 主な原因 | 最初に確認する場所 |
| :--- | :--- | :--- | :--- | :--- |
| **403** | CloudFront / WAF | WAF `BlockedRequests` | WAF ルール一致または単一 IP レート制限 | `us-east-1` Logs Insights `pf-<env>/waf-blocked-requests` |
| **500** | ECS アプリ（Flask/Gunicorn） | `HTTPCode_Target_5XX_Count` | アプリ例外、DB 接続・クエリ失敗、`FAULT_DB_500=true` | 東京 Logs Insights `pf-<env>/app-5xx-and-errors` |
| **502** | CloudFront または ALB | CF `5xxErrorRate` / `HTTPCode_ELB_5XX_Count` | VPC Origin 疎通断、ALB SG 変更、コンテナ処理中クラッシュ（OOM Exit 137） | レスポンスヘッダ確認 → ALB SG・ECS 停止タスク理由 |
| **503** | ALB | `HTTPCode_ELB_5XX_Count` + `HealthyHostCount < 1` | 正常ターゲットが 0 台（`desired=0`、起動失敗、`/health` 異常） | ALB ターゲットグループ → ECS サービス「イベント」 |
| **504** | CloudFront または ALB | `TargetResponseTime (p99)` + `HTTPCode_ELB_5XX_Count` | ネットワーク遮断（NACL/SG）、RDS ロック/フェイルオーバー/接続枯渇 | タイムアウト時間（約 30s=CF / 約 60s=ALB）→ RDS・ECS ログ |

---

## 3. 共通前提（ローカルから調査コマンドを実行する場合）

- AWS CLI のプロファイルは環境に合わせて切り替える（`dev` / `prod`）。
- すべてのコマンドはページャ停止のため `--no-cli-pager` を付与する。
- CloudFront・WAF・CloudFront アラーム操作は必ず `--region us-east-1` を明示する。
- ロールバック手順の `<STABLE_REVISION>` は、障害前に正常稼働していたタスク定義のリビジョン番号に置き換える（`aws ecs list-task-definitions --family-prefix pf-dev-app --sort DESC` で確認）。リビジョン番号は環境の作り直しやデプロイのたびに増えるため、固定値を書かない（Step 6 検証時の正常版は `:3`）。
