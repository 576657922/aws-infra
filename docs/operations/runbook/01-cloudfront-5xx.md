# Runbook 01: CloudFront 5xx エラー率急増（`pf-<env>-cf-5xx-rate`）

- **重要度**: Critical
- **対象リージョン**: `us-east-1`（メトリクス・アラーム・SNS すべて `us-east-1`）
- **発報条件**: `AWS/CloudFront` `5xxErrorRate > 5%` が 2 分連続（2/2、`treat_missing_data = notBreaching`）

---

## 1. 初動確認（どこから見るか）

1. **CloudWatch Dashboard（`pf-<env>-overview`）** を開き、Row 1（CloudFront）と Row 2（ALB）のグラフを比較する。
   - **ALB の 5xx も同時に跳ねている** → 原因は ALB 以降（ECS または RDS）。[Runbook 02](02-alb-5xx.md) / [Runbook 04](04-alb-unhealthy-or-zero-hosts.md) へ進む。
   - **CloudFront のみ 5xx で ALB にリクエストが来ていない** → CloudFront ↔ VPC Origin ↔ internal ALB 間の経路異常。
2. 外形確認で HTTP ステータスコードとレスポンスヘッダを確認する（502 / 503 / 504 の切り分け）。

```zsh
curl -i -sS --max-time 15 https://dev.chinnhouhou.com/health
```

---

## 2. 切り分け（原因特定）

### ケース A: ALB 側の 5xx も増えている場合
- `HTTPCode_ELB_5XX_Count` 増加 → [Runbook 04（HealthyHostCount / 503）](04-alb-unhealthy-or-zero-hosts.md) へ。
- `HTTPCode_Target_5XX_Count` 増加 → [Runbook 02（アプリ 500）](02-alb-5xx.md) へ。

### ケース B: CloudFront のみ 502 / 504 を返している場合（VPC Origin ↔ ALB 断）
1. **ALB セキュリティグループのインバウンド確認**: `CloudFront-VPCOrigins-Service-SG` からの TCP 80 許可が削除・改変されていないか確認する。

```zsh
aws ec2 describe-security-groups --profile dev --region ap-northeast-1 --filters Name=group-name,Values=pf-dev-alb --no-cli-pager
```

2. **VPC Origin の状態確認**（`us-east-1`）: ステータスが `Deployed` であること、紐づく ALB ARN が正しいことを確認する。

```zsh
aws cloudfront list-vpc-origins --profile dev --region us-east-1 --no-cli-pager
```

3. **サブネット NACL 確認**: `private-app` サブネットのアウトバウンド NACL がエフェメラルポート（`1024-65535`）の戻り通信を遮断していないか確認する（Step 7 の単一 AZ 障害試験などで NACL 差し替えが起きた場合も含む）。

```zsh
aws ec2 describe-network-acls --profile dev --region ap-northeast-1 --no-cli-pager
```

---

## 3. 復旧・ロールバック手順

1. **SG / NACL の手動改変が原因の場合**: Terraform の管理状態へ戻す（CI の `Terraform Apply` または緊急時は `terraform plan` で差分確認のうえ適用）。
2. **直近のデプロイ・設定変更が原因の場合**:
   - アプリ変更 → [Runbook 02](02-alb-5xx.md) のタスク定義ロールバック手順を実行。
   - インフラ PR → GitHub 上で該当 PR を `Revert` し、通常のレビュー・適用フローで元に戻す。
3. **復旧確認**:
   - `curl -i https://dev.chinnhouhou.com/health` が `200`、`/db` が `200` を返し、`X-Cache: Miss from cloudfront` であることを確認。
   - `us-east-1` のアラーム `pf-<env>-cf-5xx-rate` が `OK` に戻り、Slack に復旧通知が届いたことを確認してクローズ。
