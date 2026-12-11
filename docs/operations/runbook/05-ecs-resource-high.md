# Runbook 05: ECS CPU / メモリ高騰（`pf-<env>-ecs-cpu-high` / `pf-<env>-ecs-memory-high`）

- **重要度**: Warning
- **対象リージョン**: `ap-northeast-1`
- **発報条件**: `AWS/ECS` `CPUUtilization > 80%` または `MemoryUtilization > 80%` が 3 分連続（3/3、`notBreaching`）

---

## 1. 初動確認（どこから見るか）

1. **CloudWatch Dashboard（`pf-<env>-overview`）** の Row 1（CloudFront `Requests`）・Row 3（ECS CPU/Memory & Desired/Running）を確認する。
   - リクエスト急増と連動して CPU が上がっているか、リクエストが増えていないのにメモリだけが右肩上がり（メモリリーク兆候）かを判別する。
2. ECS Service Auto Scaling（ターゲット追跡、最小 2 〜 最大 6 タスク）が正常にスケールアウト動作しているか確認する。

```zsh
aws ecs describe-services --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --services pf-dev-app --query "services[0].{desired:desiredCount,running:runningCount,pending:pendingCount}" --no-cli-pager
```

```zsh
aws application-autoscaling describe-scaling-activities --profile dev --region ap-northeast-1 --service-namespace ecs --resource-id service/pf-dev-cluster/pf-dev-app --max-results 10 --no-cli-pager
```

---

## 2. 切り分け（原因特定）

1. **CPU 高騰の場合**:
   - CloudFront / WAF で異常アクセス（スクレイピング・負荷攻撃）がないか `us-east-1` の `pf-dev/waf-blocked-requests` を確認する。
   - 正常トラフィック増で最大タスク数（`6`）に張り付いている場合は、Auto Scaling 上限またはタスク CPU スペック（現在 `256` CPU / `512` MiB）不足。
2. **メモリ高騰の場合**:
   - リクエスト数と無関係に単調増加していればメモリリークの可能性が高い。放置すると OOMKilled（**Exit Code 137**）でコンテナが繰り返し再起動し、502 が発生する。
   - 直近に停止したタスクに Exit Code 137 が混じっていないか確認する。

```zsh
aws ecs list-tasks --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --service-name pf-dev-app --desired-status STOPPED --no-cli-pager
```

---

## 3. 復旧・緩和手順

1. **即時緩和（負荷増・スケール遅延）**: 手動で `desired-count` を増やす（最大 6 の範囲内、または一時的に上限引き上げ）。

```zsh
aws ecs update-service --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --service pf-dev-app --desired-count 4 --no-cli-pager
```

2. **メモリリーク疑いで OOM 直前の場合**: ローリング再デプロイでタスクを段階的に入れ替えてメモリを解放しつつ、直近リリースが原因なら前リビジョンへロールバックする。

```zsh
aws ecs update-service --profile dev --region ap-northeast-1 --cluster pf-dev-cluster --service pf-dev-app --force-new-deployment --no-cli-pager
```

3. **恒久対応**: 負荷が恒常的に高い場合は Terraform PR 経由でタスク定義の `cpu` / `memory` または Auto Scaling の `max_capacity` を見直す。CPU / Memory が 80% 未満に収まり、アラームが `OK` へ戻ったことを確認してクローズ。
