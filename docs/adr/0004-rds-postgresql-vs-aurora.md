# ADR-0004: データベースは RDS for PostgreSQL にする（Aurora は今は使わない）

- ステータス: 採用
- 日付: 2026-12-06
- 関連: Step 2、[ADR-0002 ネットワーク 3 層](0002-network-tiers.md)

## 背景

アプリ（Step 3 の ECS タスク）が読み書きするリレーショナル DB が必要。要件は次のとおり。

- isolated-db サブネットに置き、インターネットに出る経路を持たない
- パスワードをコードと tfstate に残さない
- dev は毎日 `destroy` / `apply` するので、作り直しが簡単で安いこと
- prod は AZ 障害でも止まらず、誤操作からデータを戻せること
- 二期でバックアップを大阪リージョンへコピーする

## 料金（東京 ap-northeast-1、AWS Price List 2026-12-02 公開分）

| 構成 | 単価 | 月額（730 時間） |
| :--- | :--- | ---: |
| RDS for PostgreSQL db.t4g.micro シングル AZ | $0.025 / 時間 | 約 $18.3 |
| RDS for PostgreSQL db.t4g.micro マルチ AZ | $0.050 / 時間 | 約 $36.5 |
| Aurora PostgreSQL db.t4g.medium（最小のプロビジョンド） | $0.113 / 時間 | 約 $82.5 |
| Aurora PostgreSQL Serverless v2 | $0.15 / ACU 時間 | 0.5 ACU 常時なら約 $54.8 |
| ストレージ: RDS gp3 / Aurora | $0.138 / GB 月 / $0.12 / GB 月 | 20 GB で $2〜3 |

インスタンス単価だけで比べると、Aurora の最小構成は RDS db.t4g.micro の約 4.5 倍。

## 決定

- **RDS for PostgreSQL 17、db.t4g.micro（Graviton）、gp3 20 GB** を `modules/database` で作る。
- **dev**: シングル AZ、削除保護なし、最終スナップショットなし、変更は即時反映、暗号化キーは AWS マネージドキー `aws/rds`。
- **prod**: マルチ AZ、削除保護あり、最終スナップショットあり、変更はメンテナンスウィンドウで反映、暗号化キーは `global/prod` に置く常駐の CMK、AWS Backup の日次バックアッププランを有効にする。
- マスターパスワードは `manage_master_user_password = true` で RDS に生成させ、Secrets Manager で管理する。
- セキュリティグループの入口は、ECS タスクのセキュリティグループからの 5432 番だけ。出口のルールは作らない。
- RDS 延長サポートは `engine_lifecycle_support` で明示的に無効にする。

## 理由

1. **運用の手間**: EC2 に PostgreSQL を入れると、パッチ適用・バックアップ・フェイルオーバーを自分で作る必要がある。RDS ならマネージドで、作品集の「マネージドサービスで可用性を確保する」方針に合う。
2. **コスト**: 個人のポートフォリオで、書き込み量も接続数も小さい。Aurora の速いフェイルオーバーや自動で増えるストレージは、この規模ではコストに見合わない。
3. **PostgreSQL**: オープンソースで、日本の現場でも採用が多い。将来 Aurora PostgreSQL に移るときも、アプリ側の変更が少ない。
4. **パスワード**: Terraform でランダムなパスワードを作って渡すと、その値が tfstate に平文で残る。RDS に生成させれば、Terraform はパスワードを一度も知らない。
5. **暗号化キー**: CMK は削除まで最低 7 日待つ必要があり、毎日作り直す dev では削除待ちのキーがたまる。prod は二期でバックアップを大阪へコピーする予定で、リージョン間コピーには CMK が必要なため CMK を使う。暗号化は作成時にしか有効にできないので、最初から有効にする。

## 検討した選択肢

- **A. RDS for PostgreSQL**（採用）
- **B. Aurora PostgreSQL（プロビジョンド）**: フェイルオーバーが速く、ストレージが 3 AZ に 6 重で保存される。最小でも月約 $82 で、今の規模には過剰。
- **C. Aurora PostgreSQL Serverless v2**: 負荷に合わせて ACU が増減する。最小 0 ACU で自動一時停止もできるが、再開まで待ち時間があり、ヘルスチェックや演習の計測がぶれやすい。0.5 ACU 常時でも RDS micro シングル AZ の約 3 倍。
- **D. EC2 に自分で PostgreSQL を入れる**: 最も安くできるが、運用を全部自分で持つことになる。
- **E. DynamoDB**: サーバーレスで安いが、Step 3 のアプリはリレーショナルな読み書きを想定しており、SQL の経験も見せたい。

## 再検討する条件

- 本番相当の負荷で CPU やメモリが足りなくなったとき（まずはインスタンスクラスを上げる）
- フェイルオーバー時間（マルチ AZ で 1〜2 分）が要件を満たさなくなったとき（Aurora を検討）
- 読み取りが増えたとき（リードレプリカ、または Aurora のリーダー）

## 結果・影響

- Step 2 単体では接続できる相手がいない（入口ルール 0 個）。Step 3 で ECS タスクのセキュリティグループを `allowed_security_groups` に渡し、「コンテナからはつながる、ほかからはつながらない」を確認する。
- マルチ AZ のスタンバイは読み取りに使えない。読み取りの分散が必要になったらリードレプリカを別に作る。
- マルチ AZ は同期レプリケーションなので、誤った DELETE もスタンバイに反映される。誤操作からの復旧は、自動バックアップ（7 日）のポイントインタイムリカバリで新しいインスタンスを作って行う。Step 7 の演習で RTO / RPO を実測する。
- dev は 1 回の検証（作成から削除まで約 1 時間）で約 0.1 USD（NAT 込み）。

## 出典

- 単価: AWS Price List API（AmazonRDS、ap-northeast-1、2026-12-02 公開分）、https://aws.amazon.com/rds/postgresql/pricing/ 、https://aws.amazon.com/rds/aurora/pricing/
- RDS と Secrets Manager: https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-secrets-manager.html
- RDS 延長サポート: https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/extended-support.html
