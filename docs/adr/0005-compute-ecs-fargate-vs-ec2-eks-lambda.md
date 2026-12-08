# ADR-0005: コンピューティング層は ECS on Fargate（ARM64）にする（EC2 / EKS / Lambda は使わない）

- ステータス: 採用
- 日付: 2026-12-08
- 関連: Step 3、[ADR-0002 ネットワーク 3 層](0002-network-tiers.md)、[ADR-0004 RDS 選定](0004-rds-postgresql-vs-aurora.md)

## 背景

private-app サブネット上で HTTP API（`/health`、`/db`）を常時稼働させ、RDS for PostgreSQL に接続するコンピューティング基盤が必要。要件は次のとおり。

- 2 AZ にまたがって最低 2 並列で動かし、1 タスク落ちても自動で復旧すること
- OS パッチやホスト管理の運用負荷を最小限に抑えること
- dev は毎日 `destroy` / `apply` できる軽さとコストであること
- ポートフォリオの規模（小規模 Web API）に見合った構成で、AWS 標準サービス（ALB / IAM / Secrets Manager / CloudWatch）と自然に連携できること

## 料金（東京 ap-northeast-1、2026-12 時点オンデマンド概算）

| 構成 | 単価目安 | 月額（730 時間、2 並列相当） |
| :--- | :--- | ---: |
| **ECS on Fargate (Linux/ARM64)** 0.25 vCPU / 0.5 GB × 2 | 約 $0.0123 / 時間・タスク | 約 $18.0（1 日約 $0.60） |
| ECS on Fargate (Linux/x86_64) 0.25 vCPU / 0.5 GB × 2 | 約 $0.0154 / 時間・タスク | 約 $22.5（ARM64 より約 25% 高い） |
| EC2 t4g.micro × 2（OS・パッチ自前管理） | $0.0108 / 時間・台 | 約 $15.8（別途 EBS・運用工数） |
| EKS コントロールプレーン + ワーカーノード | クラスターのみで $0.10 / 時間 | **クラスターのみで約 $73.0** + ノード代 |
| internal ALB × 1（ECS / EKS 共通） | 約 $0.0243 / 時間 + LCU | 約 $17.7 + LCU |

## 決定

- **Amazon ECS on Fargate（Linux / ARM64・Graviton）** を `modules/ecs-service` で構築する。
- タスクスペックは最小構成の **0.25 vCPU / 512 MB**、`desired_count = 2`（`apne1-az1` / `apne1-az4` に分散）、CPU ターゲット追跡 Auto Scaling（目標 60%、最小 2 / 最大 6）を設定する。
- **Container Insights** を有効化し、ログは CloudWatch Logs（7 日間保持）へ出力する。
- **Deployment Circuit Breaker**（`enable = true`, `rollback = true`）を有効化し、起動失敗時に自動ロールバックする。
- `aws_ecs_service` に `lifecycle { ignore_changes = [task_definition, desired_count] }` を入れ、インフラ（Terraform）・アプリリリース（CI）・タスク数（Auto Scaling）の責務を分離する。
- IAM ロールは **タスク実行ロール**（ECR 取得・Secrets Manager 読み取り・Logs 書き込み）と **タスクロール**（アプリ権限・ECS Exec 用 `ssmmessages`）を厳格に分離する。
- コンテナイメージはマルチステージ Dockerfile（非 root ユーザー実行、約 60 MB）でビルドし、常駐層 `terraform/global/dev` の ECR（プッシュ時スキャン、`IMMUTABLE` タグ、ライフサイクルポリシー）に保存する。

## 理由

1. **サーバーレス運用**: Fargate ならホスト EC2 の OS パッチ適用、AMI 更新、クラスターキャパシティ管理が不要。
2. **EKS とのコスト・複雑さ比較**: EKS はコントロールプレーンだけで月約 $73 かかり、Kubernetes のバージョンアップやアドオン運用も重い。単一 Web API の規模では過剰投資になる。
3. **ARM64（Graviton）の採用**: x86_64 より約 20% 安く、開発機（Apple Silicon Mac）とアーキテクチャが一致するためローカルビルドも高速。
4. **AWS ネイティブ連携**: Secrets Manager からの DB 認証情報注入（`valueFrom = "<secret_arn>:password::"`）、ALB の IP ターゲット登録、IAM タスクロール分離が宣言的に組める。

## 検討した選択肢

- **A. ECS on Fargate (ARM64)**（採用）
- **B. ECS on EC2 / 生 EC2**: インスタンス単価は最安だが、OS パッチ・セキュリティ更新・AMI 焼き直し・スケーリング調整の運用負担が大きい。
- **C. Amazon EKS**: マルチクラウド移植性や複雑なマイクロサービスには強力だが、コントロールプレーン固定費（約 $73/月）と運用学習コストがこの規模に見合わない。
- **D. AWS Lambda + API Gateway**: 従量課金でアイドル時コストは低いが、常時稼働かつ RDS へ継続接続する構成ではコールドスタートと DB コネクション管理（RDS Proxy 別途課金）が課題になる。

## 再検討する条件

- マイクロサービス数が増え、Kubernetes エコシステム（Argo CD、カスタムコントローラ等）が必要になったとき（EKS を検討）
- 24 時間高負荷で常時多数のタスクを回すようになり、EC2 + Savings Plans / Reserved Instances のコスト優位が運用工数を上回ったとき（ECS on EC2 を検討）
- スパイク型・非同期バッチ処理が中心になったとき（Lambda を検討）

## 結果・影響

- Step 3 の実機検証（手動 `stop-task` による単一タスク障害テスト）で、**67 秒で ALB のターゲットが 2/2 healthy に戻り、73 秒で ECS サービスが安定状態（2/2 running）に自動復旧**することを確認した（証跡: `docs/reports/step3/`）。
- dev 環境 1 回の検証（NAT + RDS + ALB + Fargate×2、約 40 分）のコストは約 $0.09 だった。
- 実際の負荷試験とコスト最適化（Fargate Spot の混載など）は Step 7・Step 8 で検証する。

## 出典

- Amazon ECS on Fargate 料金: https://aws.amazon.com/fargate/pricing/
- Amazon EKS 料金: https://aws.amazon.com/eks/pricing/
- ECS デプロイサーキットブレーカー: https://docs.aws.amazon.com/AmazonECS/latest/developerguide/deployment-circuit-breaker.html
