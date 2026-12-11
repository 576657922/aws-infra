# Runbook 02: ALB 5xx 急増（`pf-<env>-alb-elb-5xx` / `pf-<env>-alb-target-5xx`）

- **重要度**: Critical
- **対象リージョン**: `ap-northeast-1`
- **発報条件**: `HTTPCode_ELB_5XX_Count >= 5` または `HTTPCode_Target_5XX_Count >= 5`（各 2 分連続 2/2、`notBreaching`）

---

## 1. 初動確認（どこから見るか）

1. **Slack アラーム名と Dashboard Row 2 で「どちらの 5xx か」を最初に分ける**:
   - **`pf-<env>-alb-elb-5xx`（`HTTPCode_ELB_5XX_Count`）**: ALB 自身が返した 502 / 503 / 504。正常ターゲット不足・コンテナ強制終了・バックエンドタイムアウトが主因。
   - **`pf-<env>-alb-target-5xx`（`HTTPCode_Target_5XX_Count`）**: ECS コンテナ内のアプリ（Flask / Gunicorn）が返した 500。アプリバグ・環境変数ミス（`FAULT_DB_500=true`）・RDS 接続異常が主因。
2. Dashboard の Row 2〜4（ALB / ECS / RDS）を並べて確認し、健全ターゲット数や RDS 接続数に連動変化がないか見る。

---

## 2. 切り分け（原因特定）

### パターン A: `HTTPCode_ELB_5XX_Count` が増加している場合
1. ターゲットグループに正常ホストがあるか確認する → 0 台または Unhealthy がいれば [Runbook 04](04-alb-unhealthy-or-zero-hosts.md) へ。
2. 正常ホストがあるのに 502 が出る場合、ECS 停止タスクの終了コード（**Exit Code 137 = OOMKilled**）を確認する。

```zsh
aws ecs list-tasks --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --service-name pf-dev-app --desired-status STOPPED --no-cli-pager
```

3. 504（タイムアウト）の場合は [Runbook 03（レイテンシ悪化）](03-alb-latency-p99.md) および [Runbook 07（RDS）](07-rds-resource-and-connections.md) を並行確認する。

### パターン B: `HTTPCode_Target_5XX_Count` が増加している場合
1. **CloudWatch Logs Insights** で事前定義クエリ **`pf-dev/app-5xx-and-errors`** を実行し、エラーメッセージ（DB 接続タイムアウト / SQL 例外 / `FAULT_DB_500 enabled` 等）を特定する。
2. 直近のデプロイ履歴と現在稼働中のタスク定義リビジョンを確認する。

```zsh
aws ecs describe-services --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --services pf-dev-app --query "services[0].{taskDefinition:taskDefinition,desired:desiredCount,running:runningCount,deployments:deployments}" --no-cli-pager
```

3. ログに PostgreSQL 接続失敗・タイムアウトが出ている場合は、RDS の状態・フェイルオーバーイベントを確認する（[Runbook 07](07-rds-resource-and-connections.md)）。

```zsh
aws rds describe-db-instances --profile dev --region ap-northeast-1 --db-instance-identifier pf-dev-db --query "DBInstances[0].{Status:DBInstanceStatus,AZ:AvailabilityZone,MultiAZ:MultiAZ}" --no-cli-pager
```

---

## 3. 復旧・ロールバック手順

### アプリ不良リリース（バグまたは `FAULT_DB_500=true`）が原因の場合
1. 直前の安定版リビジョン（例: `pf-dev-app:<前のリビジョン番号>`）へロールバックする。
   - **推奨**: GitHub Actions の `App Deploy` ワークフローで安定版 `image_tag`（`fault_db_500 = false`）を指定して再実行する。
   - **緊急 CLI ロールバック**:

```zsh
aws ecs update-service --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --service pf-dev-app --task-definition pf-dev-app:<STABLE_REVISION> --no-cli-pager
```

2. 新タスクが起動・Healthy になり、`curl -i https://dev.chinnhouhou.com/db` が `200` を返すこと、および Slack にアラーム `OK` 通知が届いたことを確認してクローズ。

### RDS 障害が原因の場合
- Multi-AZ 環境では自動フェイルオーバー（目安 1〜2 分）を待ち、アプリが自動で再接続できることを確認する。復旧後も接続不良が続く場合は ECS サービスの強制再デプロイ（`--force-new-deployment`）でタスクを入れ替える。
