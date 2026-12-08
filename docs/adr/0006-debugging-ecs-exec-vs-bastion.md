# ADR-0006: コンテナの障害調査は ECS Exec を使う（踏み台サーバーは置かない）

- ステータス: 採用
- 日付: 2026-12-08
- 関連: Step 3、[ADR-0002 ネットワーク 3 層](0002-network-tiers.md)、[ADR-0005 ECS Fargate 選定](0005-compute-ecs-fargate-vs-ec2-eks-lambda.md)

## 背景

ECS タスクと internal ALB は `private-app` サブネットにあり、パブリック IP を持たない。Step 3 の単体検証（VPC 内部から internal ALB の `/health`・`/db` を叩く確認）や、本番運用時の切り分けでコンテナ内に入ってコマンドを実行したい場面がある。

## 決定

- 踏み台サーバー（Bastion EC2）と SSH は構築せず、**ECS Exec（AWS Systems Manager 経由）** を採用する。
- `aws_ecs_service` で `enable_execute_command = true`、タスク定義で `linuxParameters.initProcessEnabled = true` を設定する。
- 必要な IAM 権限（`ssmmessages:CreateControlChannel`、`CreateDataChannel`、`OpenControlChannel`、`OpenDataChannel`）は **タスクロール** に最小権限で付与する（タスク実行ロールには付けない）。
- ECS タスクのセキュリティグループにはインバウンド 22 番ポートを一切開けず、アウトバウンド 443 番（NAT 経由）のみで SSM と通信する。

## 理由

1. **インバウンドポートゼロ**: SSH（22 番ポート）を外部にも VPC 内にも開ける必要がなく、攻撃面を減らせる。
2. **SSH 鍵管理の廃止**: 秘密鍵の配布・ローテーション・退職者対応が不要になり、すべて IAM（Identity Center / SSO）でアクセス制御できる。
3. **監査性（トレーサビリティ）**: 誰が・いつ・どのタスクに対して `ExecuteCommand` を実行したかが AWS CloudTrail に自動記録される。
4. **コストと運用の削減**: 踏み台用 EC2 インスタンスの課金・OS パッチ適用・セキュリティ監視が不要になる。

## 検討した選択肢

- **A. ECS Exec（SSM 経由）**（採用）
- **B. パブリックサブネットに踏み台 EC2 + SSH**: 構成は分かりやすいが、22 番ポート露出・秘密鍵管理・踏み台自体のパッチ運用とコストが発生する。
- **C. プライベートサブネットに踏み台 EC2 + SSM Session Manager**: 22 番は閉じるが、Fargate コンテナの中を直接調べるには結局 ECS Exec が必要であり、EC2 の維持費だけが増える。

## 再検討する条件

- 運用上の監査要件で、コマンド入力・出力の全ログを暗号化保存する必要が出たとき（ECS クラスターの `execute_command_configuration` で KMS + CloudWatch Logs / S3 へのセッションログ出力を追加する）。
- コンテナイメージを極小化（distroless / scratch 化）してシェル自体を入れない方針に変えるとき（その場合はメトリクス・構造化ログ・分散トレース中心の調査に切り替える）。

## 結果・影響

- ローカル端末側に AWS CLI v2 と `session-manager-plugin` の導入が必要（Step 0 で導入済み）。
- Step 3 の検証では `aws ecs execute-command` で `private-app` のコンテナに入り、internal ALB の `/health`（200）、`POST /db`（201、36.63 ms）、`GET /db`（200、38.36 ms）および RDS 疎通を確認できた。
- 本番環境では開発者全員に `ecs:ExecuteCommand` を許可せず、障害対応ロールに限定し、通常は読み取り専用ログ（CloudWatch Logs）で調査する運用とする。

## 出典

- Amazon ECS Exec 公式ドキュメント: https://docs.aws.amazon.com/AmazonECS/latest/developerguide/ecs-exec.html
- ECS Exec に必要な IAM 権限: https://docs.aws.amazon.com/AmazonECS/latest/developerguide/ecs-exec.html#ecs-exec-enabling-and-using
