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
