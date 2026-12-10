# Runbook 04: ALB 正常ターゲット減少・0 台（`pf-<env>-alb-healthy-hosts-low` / `pf-<env>-alb-unhealthy-hosts`）

- **重要度**:
  - `pf-<env>-alb-healthy-hosts-low`（`HealthyHostCount < 1`）: **Critical**（`treat_missing_data = breaching`）
  - `pf-<env>-alb-unhealthy-hosts`（`UnHealthyHostCount >= 1`）: **Warning**（`treat_missing_data = notBreaching`）
- **対象リージョン**: `ap-northeast-1`
- **発報条件**: 2 分連続（2/2）

---

## 1. 初動確認（どこから見るか）

1. **まず「稼働タスクが 0 台になっている（`desired=0` や全停止）」のか、「タスクは動いているが `/health` に落ちている」のかを確認する**。
2. ECS サービスの `desiredCount` / `runningCount` / 直近イベントを即座に取得する。

```zsh
aws ecs describe-services --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --services pf-dev-app --query "services[0].{desired:desiredCount,running:runningCount,pending:pendingCount,taskDef:taskDefinition,events:events[0:5].message}" --no-cli-pager
```

3. ALB ターゲットグループのヘルス状態と失敗理由（`Reason` / `Description`）を確認する。

```zsh
aws elbv2 describe-target-health --profile dev --region ap-northeast-1 --target-group-arn "$(aws elbv2 describe-target-groups --profile dev --region ap-northeast-1 --names pf-dev-app-tg --query 'TargetGroups[0].TargetGroupArn' --output text --no-cli-pager)" --no-cli-pager
```

---

## 2. 切り分け（原因特定）

### ケース A: `desiredCount == 0` になっている（誤操作・停止操作）
- サービス側で希望タスク数が 0 に変更されているため、ALB に登録されるターゲットが 0 台になり、`HealthyHostCount` がデータ欠損 → `breaching` で発報する（リクエスト到達時は ALB が **503** を返す）。
- CloudTrail で誰が `UpdateService` を実行したか後から追跡可能。

### ケース B: `desiredCount > 0` だが `runningCount < desiredCount`（タスクが起動できない）
- イメージタグ不正（ECR Pull 失敗）、Secrets Manager 取得失敗、コマンド/ポート設定ミス、または起動直後クラッシュが疑われる → 詳細手順は [Runbook 06（タスク数不足）](06-ecs-task-shortfall.md) へ。

### ケース C: タスクは `RUNNING` だが ALB から `unhealthy` 判定されている
- `describe-target-health` の理由を確認する：
  - **`Target.Timeout`**: ALB → タスク SG（TCP 8080）の通信断、またはコンテナがポート 8080 でリッスンしていない／Worker 詰まり。
  - **`Target.ResponseCodeMismatch`**: `/health` が `200` 以外を返している（アプリコード不具合）。
- CloudWatch Logs Insights の `pf-dev/app-5xx-and-errors` でコンテナ起動ログ・例外を確認する。

---

## 3. 復旧・ロールバック手順

### ケース A（`desiredCount == 0`）の場合
1. `desired-count` を平常値（`2`）へ戻す。

```zsh
aws ecs update-service --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --service pf-dev-app --desired-count 2 --no-cli-pager
```

2. 約 1〜2 分後に 2 タスクが `RUNNING` かつターゲットグループで `healthy` になることを確認する。

### ケース B / C（不良リビジョン・設定異常）の場合
1. 直前の正常なタスク定義リビジョンへロールバックする（または GitHub Actions `App Deploy` で安定版タグを再デプロイ）。

```zsh
aws ecs update-service --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --service pf-dev-app --task-definition pf-dev-app:<STABLE_REVISION> --desired-count 2 --no-cli-pager
```

2. 復旧確認:
   - `curl -i https://dev.chinnhouhou.com/health` が `200` を返すこと。
   - `pf-dev-alb-healthy-hosts-low`（および同時発報していれば `pf-dev-alb-elb-5xx`）が `OK` に戻り、Slack へ復旧通知が届いたことを確認してクローズ。
