# 開発・検証ログ（踩坑日志）

作業中に遭遇したエラー・調査手順・解決策を随時記録する（面接「苦労したこと」回答・Zenn 記事素材）。

## テンプレート

```markdown
### YYYY-MM-DD | Step X | タイトル

- **現象**:
- **原因**:
- **調査手順**:
- **対応**:
- **学び**:
```

### 2026-12-03 | Step 0 | README のコマンドを丸ごと貼り付けたら zsh が `#` でエラー

- **現象**: README の手順（コメント付き）をターミナルにまとめて貼り付けたところ、`zsh: command not found: #` が連発。続く `cd` も失敗し、`terraform init` が空ディレクトリで実行された（「Terraform initialized in an empty directory!」）。
- **原因**: zsh は対話シェルでは `#` をコメントとして扱わない（`interactivecomments` が既定で無効）。さらに相対パスで書いていたため、ホームディレクトリから実行すると `terraform/bootstrap/...` が見つからなかった。
- **調査手順**: エラーメッセージから `#` 行がコマンドとして解釈されていることを確認 → `cd` の失敗で作業ディレクトリが `~` のままだと気づいた。
- **対応**: 手順書のコマンドはコメントなし・絶対パス・1 行ずつ実行に変更。リソースは何も作成されていなかった。
- **学び**: 手順書はコピペされる前提で書く（コメントを分離、絶対パス、`&&` で前提が崩れたら止まるように）。`terraform init` が空ディレクトリでも成功扱いになる点は要注意。

### 2026-12-03 | Step 0 | bootstrap の state をローカルから S3 へ移行

- **現象**: state バケット自体を Terraform で作るため、最初から S3 backend を使えない（鶏と卵の問題）。
- **原因**: backend のバケットは `terraform init` の時点で存在している必要があり、backend ブロックでは変数も使えない。
- **調査手順**: 公式ドキュメントで `-migrate-state` の挙動と S3 backend の `use_lockfile`（v1.11 以降。DynamoDB ロックは deprecated）を確認。
- **対応**: ① backend をコメントアウトしたままローカル state で `apply` → ② `backend.tf` を有効化（バケット名は直書き）→ ③ `terraform init -migrate-state` → ④ `terraform plan` が `No changes` になることを dev / prod で確認。ローカルには 0 バイトの `terraform.tfstate` と `.backup` が残るが、どちらも `.gitignore` 済み。
- **学び**: 移行後に `plan` で差分ゼロを確認するのが完了判定。management アカウントの state は今のところローカルのみ（Budgets と異常検知だけなので `import` で復旧可能）。Phase 2 で OU/SCP を管理する際に専用バケットへ移す。

### 2026-12-05 | Step 1 | Reachability Analyzer で app 層も「到達不可」になった

- **現象**: 検証用に app 層・db 層の ENI から Internet Gateway（IGW）までのパスを作って分析したところ、db 層（期待値 false）だけでなく、NAT 経由で外に出られるはずの app 層まで `NetworkPathFound = false` になった。
- **原因**: 宛先を IGW にすると、Reachability Analyzer は「送信元から IGW へ直接出られるか」だけを判定する。送信元のルートテーブルに IGW 向けルートがあり、送信元にパブリック IP が付いていることが前提で、NAT Gateway を経由する経路はたどらない。
- **調査手順**: `aws ec2 describe-network-insights-analyses` で Explanations を確認し、`NO_ROUTE_TO_DESTINATION` と `IGW_PUBLIC_IP_ASSOCIATION_FOR_EGRESS` を確認 → app 層のルートテーブルは `0.0.0.0/0 → NAT` で正しいため、ツール側の判定条件の問題と判断した。
- **対応**: app 層のパスは宛先 IGW をやめ、`filter_at_source.destination_address = "8.8.8.8"`（インターネット上の IP）＋ポート 443 に変更。db 層は対照として宛先 IGW のまま。再分析で app = true、db = false となり、スクリーンショットを `docs/reports/step1/` に保存した。
- **学び**: 検証ツールが「何を」判定しているかを先に確認する。期待値 true の対照群（app 層）を一緒に流していたので、db 層の false が設定の正しさなのかツールの誤用なのかを切り分けられた。分析は 1 回 0.10 USD かかるため、Step 1 以降は `enable_reachability_check = false` で無効化する。

### 2026-12-05 | Step 1 | `destination_ip` だけ指定すると MissingParameter

- **現象**: 上記の修正で最初に `aws_ec2_network_insights_path` の `destination_ip = "8.8.8.8"` だけを指定したところ、`apply` 時に `MissingParameter` エラーになった。
- **原因**: `destination_ip` は宛先リソース（`destination`）と組み合わせて使う項目で、宛先リソースなしでインターネット上の IP を指定する場合は `filter_at_source` を使う必要がある。
- **調査手順**: エラーメッセージと AWS provider のドキュメント、API リファレンス（`CreateNetworkInsightsPath` の `FilterAtSource`）を確認。
- **対応**: `filter_at_source { destination_address = "8.8.8.8"  destination_port_range { from_port = 443  to_port = 443 } }` に書き換え。db 層は従来どおり `destination`（IGW）と `destination_port` を使い、`dynamic` ブロックで app 層だけに付けた。
- **学び**: provider の引数名が API のどのパラメータに対応しているかまで見ると、エラーの意味が早く分かる。

### 2026-12-06 | Step 2 | RDS 延長サポートがデフォルトで有効になっていた

- **現象**: dev に RDS for PostgreSQL 17 を作り、コンソールの「設定」タブで確認したところ、「RDS 延長サポート: 有効」と表示されていた。Terraform では何も指定していなかった。
- **原因**: `aws_db_instance` の `engine_lifecycle_support` を省略すると、AWS のデフォルト（延長サポート有効）になる。エンジンの標準サポートが終わると自動で延長サポートに入り、1 vCPU あたり 0.12 USD/時間（1〜2 年目、東京）が追加でかかる。db.t4g.micro は 2 vCPU なので、インスタンス本体（0.025 USD/時間）の約 10 倍になる。
- **調査手順**: コンソールの表示 → AWS Price List API（AmazonRDS、ap-northeast-1）で `ExtendedSupport` の単価を確認 → Terraform provider のドキュメントで `engine_lifecycle_support` の値を確認。
- **対応**: `engine_lifecycle_support = "open-source-rds-extended-support-disabled"` を明示した。PostgreSQL 17 の標準サポートはまだ数年先なので、今回の検証では費用は発生していない。
- **学び**: 「何も書かない＝何も起きない」ではない。デフォルト値で課金が始まる設定は、コードに明示しておく。apply 後にコンソールで設定を一通り見るのは、こういう見落としを拾うのに役立つ。

### 2026-12-06 | Step 2 | for_each のキーに、まだ決まっていない ID を使えない

- **現象**: DB セキュリティグループの入口ルールを「許可するセキュリティグループのリスト」で受け取る形にすると、Step 3 で ECS のセキュリティグループと DB を同じ apply で作るときに、plan で `Invalid for_each argument` になる（Terraform の仕様として事前に確認した）。
- **原因**: `for_each` のキーは plan の時点で確定している必要がある。新しく作るセキュリティグループの ID は apply するまで決まらない。
- **対応**: 変数を `map(string)` にして、キーは自分で決めた名前（例: `ecs`）、値をセキュリティグループ ID にした。キーが固定なので plan でルールの数が決まる。
- **学び**: モジュールの入力を作るときは、「同じ apply で作られる値が入ってくるか」を先に考える。
