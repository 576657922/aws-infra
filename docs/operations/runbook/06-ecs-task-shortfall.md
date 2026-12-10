# Runbook 06: ECS 稼働タスク数が希望数を下回る（`pf-<env>-ecs-running-below-desired`）

- **重要度**: Critical
- **対象リージョン**: `ap-northeast-1`
- **発報条件**: `ECS/ContainerInsights` Metric Math `DesiredTaskCount - FILL(RunningTaskCount, 0) > 0` が 3 分連続（3/3、`notBreaching`）

> 補足: `HealthyHostCount` がまだ 1 台残っている状態（例: `Desired=2` に対し `Running=1` で冗長性喪失）や、デプロイ時に新タスクが起動失敗ループに陥った状態を捕捉するためのアラーム。

---

## 1. 初動確認（どこから見るか）

1. ECS サービスの現在値（`desiredCount` / `runningCount` / `pendingCount`）とデプロイ状況・最新イベントを確認する。

```zsh
aws ecs describe-services --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --services pf-dev-app --query "services[0].{desired:desiredCount,running:runningCount,pending:pendingCount,deployments:deployments,events:events[0:8].message}" --no-cli-pager
```

2. 起動失敗して停止した直近タスクの一覧を取得する。

```zsh
aws ecs list-tasks --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --service-name pf-dev-app --desired-status STOPPED --no-cli-pager
```

---

## 2. 切り分け（原因特定）

取得した停止タスク ARN を指定し、`stoppedReason`・`stopCode`・コンテナの `exitCode` と `reason` を確認する（`<TASK_ARN>` を置換して実行）。

```zsh
aws ecs describe-tasks --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --tasks <TASK_ARN> --query "tasks[0].{stopCode:stopCode,stoppedReason:stoppedReason,containers:containers[].{name:name,exitCode:exitCode,reason:reason}}" --no-cli-pager
```

代表的な停止理由と対処の対応表：

| `stopCode` / `stoppedReason` の特徴 | 原因 | 確認ポイント |
| :--- | :--- | :--- |
| `CannotPullContainerError` | 存在しない ECR イメージタグ、NAT Gateway 通信断、または Execution Role 権限不足 | タスク定義の `image` タグ、ECR リポジトリ、NAT/SG（443 出站） |
| `ResourceInitializationError` (Secrets Manager) | DB シークレット取得失敗（Execution Role の `secretsmanager:GetSecretValue` / KMS 権限） | `pf-<env>-ecs-exec` ロールと `DB_USER`/`DB_PASSWORD` ARN |
| `EssentialContainerExited` (`exitCode != 0`) | 起動コマンド誤り、アプリ起動時クラッシュ、または OOM（`exitCode: 137`） | CloudWatch Logs `/ecs/pf-<env>-app`（クエリ `pf-dev/app-5xx-and-errors`） |
| `Task failed ELB health checks` | `/health` 応答失敗・ポート不一致 | ALB ターゲットグループ設定（8080 / `/health`）とコンテナログ |

---

## 3. 復旧・ロールバック手順

1. **デプロイ中の起動失敗の場合**:
   - 本サービスは `deployment_circuit_breaker`（`rollback = true`）を有効化しているため、ECS が連続起動失敗を検知すると自動で直前リビジョンへロールバックする。
   - 自動ロールバックを待たず即時戻したい場合は、安定版タスク定義リビジョンを指定して更新する。

```zsh
aws ecs update-service --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --service pf-dev-app --task-definition pf-dev-app:<STABLE_REVISION> --no-cli-pager
```

2. **ネットワーク / IAM 変更が原因の場合**: 該当の Terraform PR を `Revert` して修復する。
3. **復旧確認**:
   - `describe-services` で `runningCount == desiredCount` かつ `deployments` が `PRIMARY` 1 本に収束していること。
   - Dashboard Row 3 で `DesiredTaskCount` と `RunningTaskCount` が一致し、アラーム `pf-<env>-ecs-running-below-desired` が `OK` へ戻ったことを確認してクローズ。
