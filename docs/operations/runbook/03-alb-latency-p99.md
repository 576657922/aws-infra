# Runbook 03: ALB p99 レイテンシ悪化（`pf-<env>-alb-latency-p99`）

- **重要度**: Warning
- **対象リージョン**: `ap-northeast-1`
- **発報条件**: `AWS/ApplicationELB` `TargetResponseTime`（`extended_statistic = p99`）`> 2.0 秒` が 3 分連続（3/3、`notBreaching`）

---

## 1. 初動確認（どこから見るか）

1. **CloudWatch Dashboard（`pf-<env>-overview`）** を開き、以下 3 点を同時に比較する：
   - Row 2: `TargetResponseTime` で **p99 だけ跳ねている**（一部リクエストの遅延）のか、**Average も同時に跳ねている**（全体の性能劣化）のか。
   - Row 3: ECS の `CPUUtilization` / `MemoryUtilization` と `RunningTaskCount`。
   - Row 4: RDS の `CPUUtilization` と `DatabaseConnections`。
2. **CloudWatch Logs Insights** で事前定義クエリ **`pf-dev/app-slow-db-requests`** を実行し、`/db` の処理時間（`db_ms`）が伸びているかを確認する。

---

## 2. 切り分け（原因特定）

1. **リクエスト数急増（スパイク・攻撃）かを確認**:
   - Row 1 の CloudFront `Requests` および `us-east-1` の WAF ログ（クエリ `pf-dev/waf-blocked-requests`）を確認し、異常トラフィックの有無を判別する。
2. **ECS 側ボトルネックかを確認**:
   - ECS CPU / Memory が 80% 近く張り付いており、Auto Scaling（最小 2 〜 最大 6）が上限に達している、またはスケールアウトが追いついていないか確認する。

```zsh
aws application-autoscaling describe-scaling-activities --profile dev --region ap-northeast-1 --service-namespace ecs --resource-id service/pf-dev-cluster/pf-dev-app --max-results 10 --no-cli-pager
```

3. **RDS 側ボトルネックかを確認**:
   - アプリログの `db_ms` が数秒台になっている、または `connect_timeout=3` でタイムアウトしている場合は、RDS CPU・接続数・ロック競合を調査する（[Runbook 07](07-rds-resource-and-connections.md)）。
   - `app.py` はリクエストごとに短接続を張る軽量実装のため、高同時接続時は `DatabaseConnections` 増加と接続ハンドシェイク待ちがボトルネックになりやすい。

---

## 3. 復旧・緩和手順

1. **一時的な負荷増で Auto Scaling 待ちの場合**: 手動で `desired-count` を引き上げて先行スケールアウトする（例: `4`）。

```zsh
aws ecs update-service --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --service pf-dev-app --desired-count 4 --no-cli-pager
```

2. **悪性ボット・過剰リクエストが原因の場合**: WAF レート制限（`waf_rate_limit`）の引き下げ、または対象 IP ブロックルールの追加を Terraform PR 経由で適用する。
3. **DB 起因の恒久対策**: 接続プール導入、インデックス見直し、または RDS インスタンスクラス引き上げを検討し、改善後に `TargetResponseTime (p99)` が `2.0 秒` 未満へ安定しアラームが `OK` へ戻ったことを確認する。
