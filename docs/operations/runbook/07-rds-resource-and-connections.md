# Runbook 07: RDS リソース逼迫・接続数急増（`rds-cpu-high` / `rds-free-storage-low` / `rds-connections-high`）

- **重要度**:
  - `pf-<env>-rds-free-storage-low`（`FreeStorageSpace < 2 GiB`、`300s × 2`）: **Critical**
  - `pf-<env>-rds-cpu-high`（`CPUUtilization > 80%`、`60s × 3`）: **Warning**
  - `pf-<env>-rds-connections-high`（`DatabaseConnections > 60`、`60s × 3`）: **Warning**
- **対象リージョン**: `ap-northeast-1`

---

## 1. 初動確認（どこから見るか）

1. **CloudWatch Dashboard（`pf-<env>-overview`）** の Row 4（RDS CPU / Connections / FreeStorageSpace）と Row 2（ALB 5xx / p99 遅延）を同時に確認し、アプリ側へ 500 やタイムアウトが波及していないか把握する。
2. RDS インスタンスのステータス・ストレージ残量・イベントを確認する。

```zsh
aws rds describe-db-instances --profile dev --region ap-northeast-1 --db-instance-identifier pf-dev-db --query "DBInstances[0].{Status:DBInstanceStatus,Class:DBInstanceClass,AllocatedStorageGB:AllocatedStorage,MultiAZ:MultiAZ,AZ:AvailabilityZone}" --no-cli-pager
```

```zsh
aws rds describe-events --profile dev --region ap-northeast-1 --source-identifier pf-dev-db --source-type db-instance --duration 60 --no-cli-pager
```

---

## 2. 切り分け（原因特定）

### アラーム A: `FreeStorageSpace < 2 GiB`（最優先）
- ストレージが 0 になると `STORAGE_FULL` 状態となり書き込み不可・インスタンス停止に直結する。
- 主な原因: 大量データ挿入（負荷試験残骸など）、長時間のトランザクションやレプリケーションスロットによる WAL 蓄積、エラーログ肥大。

### アラーム B: `DatabaseConnections > 60`
- `db.t4g.micro`（メモリ 1 GiB）の PostgreSQL `max_connections` 上限は約 80〜110 のため、60 超過は枯渇寸前の危険域。
- ECS のタスク数・同時リクエスト増（`app.py` の短接続が同時多発）または未解放コネクション（コネクションリーク）を確認する。
- CloudWatch Logs Insights の `pf-dev/app-5xx-and-errors` に `too many clients already` や `connection timeout expired` が出ていないか確認する。

### アラーム C: `CPUUtilization > 80%`
- スロークエリ、フルテーブルスキャン（インデックス欠落）、または同時接続急増によるコンテキストスイッチ過多が主因。
- CloudWatch Logs Insights の `pf-dev/app-slow-db-requests` で `db_ms` が跳ねていないか確認する。

---

## 3. 復旧・対処手順

### `FreeStorageSpace` 逼迫時の緊急拡張
- RDS ストレージのオンライン拡張はダウンタイムなしで実施可能（ただし一度増やすと縮小不可、連続変更は 6 時間クールダウンあり）。緊急対応後は必ず Terraform の `allocated_storage` にも反映してドリフトを解消する。

```zsh
aws rds modify-db-instance --profile dev --region ap-northeast-1 --db-instance-identifier pf-dev-db --allocated-storage 30 --apply-immediately --no-cli-pager
```

### `DatabaseConnections` / `CPU` 逼迫時の緩和
1. **負荷試験や異常リクエストが原因の場合**: テスト停止、または WAF レート制限強化で流入を抑える。
2. **アプリの接続リーク・滞留が原因の場合**: ECS タスクをローリング再起動して古いセッションを一掃する。

```zsh
aws ecs update-service --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --service pf-dev-app --force-new-deployment --no-cli-pager
```

3. **恒久対策**:
   - アプリ側に接続プール（例: `psycopg_pool`）または RDS Proxy を導入する。
   - Terraform PR 経由でインスタンスクラス（`db.t4g.small` 等）引き上げ・ストレージオートスケーリング上限（`max_allocated_storage`）設定を検討する。
4. **復旧確認**: 該当メトリクスがしきい値内へ戻り、`/db` の読み書きが `200` / `201` で応答し、Slack に `OK` 通知が届いたことを確認してクローズ。
