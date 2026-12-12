# 開発・検証ログ（つまずきと対処の記録）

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

### 2026-12-07 | Step 3 | ECS タスクの最小権限 SG で VPC DNS（53 番）と Trivy 検出を設計段階で整理

- **現象**: `aws_security_group` を Terraform で作ると AWS 既定の全アウトバウンド許可が消えるため、タスク SG の出口を 443（AWS API）と 5432（RDS）だけに絞ると、RDS や ALB のホスト名解決（VPC DNS `10.10.0.2:53`）が通らなくなる。また、`trivy config` を走らせたところ、internal ALB の HTTP 80 リスナー（`AVD-AWS-0054`）とタスクの 443 出口（`AVD-AWS-0104`）が CRITICAL として検出された。
- **原因**: VPC 内部の DNS リゾルバ通信も ENI のセキュリティグループ出口ルールの対象になる。また Trivy の静的ルールは「internal ALB の前段に CloudFront があること（Step 4）」や「NAT 経由で AWS API に出ること（ADR-0003）」といったアーキテクチャ上の前提までは認識しない。
- **調査手順**: 実装時の設計レビューで VPC DNS の通信経路（UDP/TCP 53 → VPC CIDR）を確認し、`trivy config --severity HIGH,CRITICAL` をローカル実行して検出項目を洗い出した。
- **対応**: タスク SG に `var.vpc_cidr` 宛の UDP/TCP 53 出口を追加。また、`alb.tf` の 2 箇所には設計根拠（CloudFront 終端・ADR-0003）を添えた `# trivy:ignore:` コメントを付与し、`trivy config` 0 件にした。
- **学び**: アウトバウンドを絞るときは DNS（53 番）を忘れやすい。静的スキャンの例外は「なぜ安全か」をコード横に明記しておくと、Step 5 の CI ゲートやレビュー時に意図が伝わる。

### 2026-12-07 | Step 3 | ECS コンソールの「イベント」と「イベント履歴」の混同＆タスク復旧時間の実測

- **現象**: 手動でタスクを 1 つ停止したあとの自動復旧ログをコンソールで確認しようとしたところ、クラスター画面の「イベント履歴」タブを開いてしまい、`Log group '/aws/ecs/containerinsights/pf-dev-cluster/performance' does not exist` エラーが出た。
- **原因**: ECS コンソールにはクラスター側の「イベント履歴（Event Capture 有効化が必要なクエリ機能）」と、サービス配下の「イベント（無料で見られるサービス標準イベント一覧）」の 2 種類があり、確認場所を間違えていた。
- **調査手順**: クラスター一覧からサービス `pf-dev-app` の詳細へ入り、サービス配下の「イベント」タブを確認。あわせて CLI で停止時刻から ALB ターゲットヘルス・ECS 実行数の推移を 5 秒ごとに計測した。
- **対応**: サービス配下の「イベント」タブで `deregistered` → `draining` → `started 1 tasks` → `registered` → `steady state` の一連の証跡を取得し `docs/reports/step3/ecs-events.png` に保存。実測復旧時間は **ALB 2/2 healthy まで 67 秒、ECS 安定状態まで 73 秒** だった。
- **学び**: 障害試験の証跡は「CLI の秒単位ログ」と「コンソールのイベント画面」をセットで残すと説得力が高い。なお、`module.database` と `module.ecs` が互いの出力を参照しても、Terraform はリソース単位の DAG で依存解決するため循環依存にはならず、Step 2 で予定どおり `{ ecs = module.ecs.task_security_group_id }` をそのまま接続できた。

### 2026-12-08 | Step 4 | 既存サイトを止めないサブドメイン NS 委任と ACM 検証の鶏と卵問題

- **現象**: ルートドメイン `chinnhouhou.com` が既存のポートフォリオサイトで稼働中のため、ネームサーバー全体を Route 53 に移すと既存サイトが止まる。また、`global/dev` に Route 53 ホストゾーンと `aws_acm_certificate_validation` を同時に書いて初回 `apply` すると、親ドメイン側へ NS レコードを登録する前に ACM 検証待ちで最大 45 分ブロックしてしまう。
- **原因**: ACM の DNS 検証はパブリック DNS から検証用 CNAME を引けることが前提だが、親ドメインにサブドメイン NS を登録するまでは Route 53 ホストゾーンに到達できない。また、レジストラ管理画面で NS レコードを追加した際、末尾ドット（FQDN 形式）やブラウザ翻訳プラグインの干渉で `Content is required.` となり保存できない事象もあった。
- **調査手順**: `dig +short NS chinnhouhou.com` で既存 DNS を確認し、`dev.chinnhouhou.com` が未使用であることを確認。初回 `apply` 用に `enable_acm_validation` 変数を用意して段階実行した。
- **対応**: ① `apply -var enable_acm_validation=false` でホストゾーン・ACM 申請・検証 CNAME だけ先行作成し 4 本の NS を取得 → ② 親ドメイン DNS に `dev` の NS 4 本（末尾ドット付き FQDN）を追加し `dig +short NS dev.chinnhouhou.com @8.8.8.8` で伝播を確認 → ③ 再度 `apply`（デフォルト `true`）し約 30 秒で証明書発行を完了。既存サイトへの影響はゼロ。
- **学び**: 外部 DNS との連携を含む初回構築は「委任先を作って NS を出す」フェーズと「検証を待つ」フェーズをスイッチで分けられるようにしておくと安全。

### 2026-12-08 | Step 4 | 公開 10 分で海外スキャン到来＆WAF ログ検索で `--limit 3` が空を返す罠

- **現象**: CloudFront ＋ WAF を構築して XSS テスト（`?q=<script>` → 403）を通した直後、`aws logs filter-log-events --log-group-name aws-waf-logs-pf-dev --filter-pattern "BLOCK" --limit 3` を実行したところ、`events` が空で `nextToken` だけ返ってきた。また WAF ダッシュボードを開くと、証明書発行から約 10 分後にフランス IP（`207.180.212.210`）から Vite 脆弱性スキャン（`/@id/__vite-browser-external...`）が大量に来ていた。
- **原因**: `filter-log-events` の `--limit` は「1 ページあたりにサーバー側でスキャンする生イベント数」の上限であり、先頭 3 件が `ALLOW` ログだと `BLOCK` にマッチしないまま空配列＋`nextToken` で返る仕様。また、ACM 証明書を発行すると Certificate Transparency（CT）ログにドメインが公開されるため、直後から自動ボットのスキャン対象になる。
- **調査手順**: WAF コンソールの「保護パック → ダッシュボード → サンプルリクエスト」で `AWSManagedRulesCommonRuleSet` による `BLOCK` 証跡を確認し、CLI オプションの仕様（`--limit` vs `--max-items`）を確認した。
- **対応**: WAF の自動ブロック証跡を `docs/reports/step4/waf-blocked-requests.png` に保存。CLI でフィルタ検索する際は `--limit` ではなく `--max-items`（CLI 側でページングして一致件数を集める）を使う運用に整理した。
- **学び**: パブリック DNS と証明書を出した瞬間からインターネット上のボットにスキャンされるため、エッジに WAF マネージドルールを最初から置いておく価値を実体験できた。AWS CLI の `--limit` と `--max-items` の違いも実務でハマりやすいポイント。

### 2026-12-09 | Step 5 | GitHub の 2026 年 Immutable OIDC Subject 既定有効化で `AssumeRoleWithWebIdentity` が拒否された

- **現象**: PR #7 で `terraform-plan.yml` を初回実行したところ、`gitleaks`・`fmt`・`tflint`・`trivy` の 4 項目は全通過したものの、AWS OIDC ログインで `Not authorized to perform sts:AssumeRoleWithWebIdentity` が発生し 12 回リトライ後に失敗した。
- **原因**: AWS 側の信頼ポリシー（Step 0 で作成）は従来のリポジトリ名形式 `repo:576657922/aws-infra:pull_request` を `StringEquals` で待っていたが、GitHub は 2026 年 7 月以降の新規・改名リポジトリに **Immutable OIDC Subject（`use_immutable_subject: true`）** を既定で有効化しており、実際には不変の数字 ID 付きで `repo:576657922@131113404/aws-infra@1480461783:pull_request` を送信していた。
- **調査手順**: ① `aws iam get-role` で `pf-dev-gha-plan` の信頼ポリシーが正しいことを確認 → ② `aws cloudtrail lookup-events --lookup-attributes AttributeKey=EventName,AttributeValue=AssumeRoleWithWebIdentity` の `userName` と `gh api repos/576657922/aws-infra/actions/oidc/customization/sub` で実際の `sub_claim_prefix` を特定。
- **対応**: GitHub 側のセキュリティ機能を無効化したりワイルドカードへ緩めたりせず、`terraform/bootstrap/{dev,prod}/variables.tf` の `github_repository` を不変 ID 形式（`576657922@131113404/aws-infra@1480461783`）へ更新し、両アカウントに `apply`。直後の再実行で `plan` を含む全 6 項目が緑で完了した。
- **学び**: OIDC の `AccessDenied` は設定を勘で弄らず、CloudTrail の `AssumeRoleWithWebIdentity` イベントにある実際の `userName`（＝JWT の `sub`）を見るのが最短。数字 ID 固定により、リポジトリ改名・削除後の Repo-jacking 攻撃も防げる。

### 2026-12-09 | Step 5 | `.github/workflows/` の初回プッシュ拒否（`workflow` スコープ不足）と Trivy 例外のファイル単位管理

- **現象**: ① ワークフロー 4 本を追加して `git push` したところ、`refusing to allow an OAuth App to create or update workflow ... without workflow scope` でリモートに拒否された。② また、CI ゲートとして `trivy config --severity HIGH,CRITICAL --exit-code 1 terraform` を組み込む前段チェックで、Step 0〜2 の意図的な設定 3 件（`reachability.tf` の探針 SG 出向許可 `AVD-AWS-0104`、および state / Flow Logs バケットの SSE-S3 `AVD-AWS-0132`）が検出された。
- **原因**: ① GitHub は通常のリポジトリ操作（`repo`）と CI 定義の変更（`workflow`）をスコープ分離しており、ローカルの `gh` CLI 認証トークンに `workflow` スコープが付与されていなかった。② Trivy の標準ルールはコスト・検証目的で意図的に選んだ例外までは判断できない。
- **調査手順**: `gh auth status` で現在のトークンスコープを確認。またローカルで `trivy config --report summary` を実行し、全検出箇所を一覧化して設計意図と照合した。
- **対応**: ① `gh auth refresh -h github.com -s workflow` で必要スコープを付与してプッシュ。② ルール全体を無効化するのではなく、リポジトリルートに `.trivyignore.yaml` を配置して該当 3 ファイルのパスと理由（`statement`）を明示限定し、新規コードの違反は引き続き CI で遮断する構成にした。
- **学び**: CI のセキュリティゲートは「全部緩めて通す」のではなく、意図的な例外だけパス単位・理由付きで管理することで監査性と開発速度を両立できる。

### 2026-12-10 | Step 6 | 全タスク停止で `HealthyHostCount` のデータポイント自体が消える（`breaching` で検知）

- **現象**: `aws ecs update-service --desired-count 0` で全タスクを止めたところ、ダッシュボードの `HealthyHostCount` の線が 0 に下がるのではなく、途中で途切れた。
- **原因**: ターゲットグループに登録されたターゲットが 0 台になると、ALB は `HealthyHostCount` のデータポイントを送らなくなる。既定の `treat_missing_data = "missing"` のままだと、アラームは `INSUFFICIENT_DATA` になり、`ALARM` にならない。
- **調査手順**: `describe-alarms` の `StateUpdatedTimestamp` と、Slack に届いたカードの `StateReason` を確認した。
- **対応**: 設計段階で `HealthyHostCount < 1` だけ `breaching` にしていた。障害注入後 9 分 46 秒（16:59:33 JST）に `ALARM` になった。Slack のカードには `no datapoints were received for 2 periods and 2 missing datapoints were treated as [Breaching]` と表示された。
- **学び**: 「0 になる」と「データが来ない」は別物。止まったときに値が出なくなるメトリクスは、欠損データを異常として扱わないと、全停止という一番大きな障害で鳴らない。

### 2026-12-10 | Step 6 | 同じ障害でもアラームごとに検知時間が大きく違った

- **現象**: `desired_count = 0`（16:49:47 JST）の障害注入に対して、`ALARM` になるまでの時間が `HTTPCode_ELB_5XX_Count` 4 分 48 秒、CloudFront `5xxErrorRate` 6 分 27 秒、`HealthyHostCount < 1` 9 分 46 秒とばらついた。なお、注入後 37 秒の最初の計測時点で、すでに 503 が返っていた。
- **原因（推定）**: 5xx 系は 5 秒ごとに送ったリクエストから、すぐにエラー件数のデータが作られる。一方 `HealthyHostCount` は「データが来ない」ことで判定するため、遅れて届くデータを待つ分、判定が遅くなると考えられる。CloudFront は `us-east-1` へのメトリクス送信に時間がかかる。
- **対応**: 設計は変えずに、実測値を報告書に記録した。
- **学び**: リクエストがある時間帯は 5xx 系が先に鳴り、リクエストがない夜間は `breaching` の `HealthyHostCount` が最後の砦になる。2 種類のアラームでお互いを補う構成になっている。検知を速めるには評価期間を短くするが、誤報が増えるので、目標とする検知時間を先に決める必要がある。

### 2026-12-10 | Step 6 | 環境の初回構築直後にアラームが発報する

- **現象**: `terraform apply` の直後、障害を起こす前に `pf-dev-alb-healthy-hosts-low`（16:34 JST）などが Slack に `ALARM` として届いた。`pf-dev-ecs-running-below-desired` も 16:39:44 JST に `ALARM → OK` と遷移した。
- **原因**: アラームはタスクの起動やターゲット登録より先に作られる。タスクが `RUNNING` になるまでの数分間は、ターゲット 0 台・稼働タスク不足の状態になる。
- **対応**: 想定どおりの動作として扱い、検証では全アラームが `OK` になってから障害を注入した。
- **学び**: 構築直後のアラームは誤報ではなく、設計どおり鳴っている証拠でもある（`running-below-desired` の Metric Math が実際に動くことも、ここで確認できた）。Step 12 の Blue/Green では、デプロイ前に関連アラームが `OK` であることを確認する手順を入れる。

### 2026-12-10 | Step 6 | タスクを起動失敗させても `RunningTaskCount < DesiredTaskCount` が発報しなかった（未解決）

- **現象**: 存在しないイメージタグ（`nonexistent-step6-test`）を指定したタスク定義 `pf-dev-app:4` を登録し、`desired_count = 0` の状態から `--task-definition pf-dev-app --desired-count 2` で更新した。サービスのイベントには `CannotPullContainerError` が繰り返し出たが、`describe-services` は `running: 2` を返し、アラームは `OK` のままだった。
- **原因**: 未解明。サービスのタスク定義は `:4` のままで、ロールバックしたようには見えない。また `registered 2 targets` のイベントが起動失敗より前に出ており、どのタスクが登録されたのかが分からない。調査する前に環境を `destroy` してしまった。
- **調査手順（次回）**: `describe-services` の `deployments` 配列で、デプロイごとの `taskDefinition`・`runningCount`・`rolloutState` を確認する。`describe-tasks` で `RUNNING` のタスクがどのリビジョンかを確認する。
- **対応**: Step 7 の障害試験で再検証する。CLI で登録した `pf-dev-app:4` は Terraform の管理外なので、`aws ecs deregister-task-definition` で登録解除する。
- **学び**: 期待した結果が出なかったとき、その場の推測で説明を付けない。環境を消す前に、判断に必要な情報（今回は `deployments` 配列）を取っておく。

### 2026-12-10 | Step 6 | コンソールのリージョン違いと、`destroy` 中の DNS 解決失敗

- **現象**: ① CloudWatch コンソールでアラームが 1 本も表示されなかった。② `terraform destroy` の途中で `lookup sns.ap-northeast-1.amazonaws.com: no such host` が出て止まった。
- **原因**: ① コンソール右上のリージョンが「米国 (オハイオ)」になっていた。CloudWatch のアラームとダッシュボードはリージョンごとのリソース。② ローカルのネットワーク（DNS）が一時的に不安定になった。AWS 側の問題ではない。
- **対応**: ① 東京に切り替えて確認した。CloudFront のアラームを見るときは `us-east-1` に切り替える。② ネットワークの回復を確認してから `destroy` を再実行し、`Resources: 90 destroyed` で完了した。
- **学び**: 2 リージョン構成では、コンソールで「何もない」ときにまずリージョンを疑う。Terraform は途中で止まっても再実行すれば続きから処理されるので、慌てて state を触らない。

### 2026-12-11 | Step 7 | RDS フェイルオーバーで `/health` まで全面停止し、5xx は 0 件だった

- **現象**: FIS で `forceFailover = true` を実行すると、DB の切り替え（35 秒）に対して、アプリは `/health` を含めて約 77 秒全面停止した。DB の切り替えが終わっても旧タスクは戻らず、ECS がヘルスチェック失敗でタスクを入れ替えて復旧した。この間、ALB と CloudFront の 5xx は 0 件で、5xx 系のアラームは 1 本も鳴らなかった。
- **原因（推定）**: DB 接続は `connect_timeout=3` だけで、接続後の待ち時間に上限がなかった。旧プライマリが応答しなくなり、処理中のリクエストが待ち続けて gunicorn の 8 スレッドが全て埋まった。`/health` は DB を見ないが、同じスレッドを使うため順番が回ってこなかった。クライアント（k6）が 10 秒で切断したので、ALB はエラーとして数えなかった。
- **調査手順**: アプリログが 16:46:21 に途絶えたこと（ELB ヘルスチェックのアクセスログも含む）、RDS イベントのタイムライン、ALB の分単位メトリクスを突き合わせた。
- **対応**: DB 接続に `tcp_user_timeout=5000`、TCP keepalive（idle 3 秒・interval 1 秒・count 2）、`statement_timeout=5000` を追加した。報告書の当初案は `statement_timeout` だけだったが、これは DB 側で動くタイマーなので、DB が応答しない今回のケースには効かない。アプリ側で待ちを打ち切る設定が必要。2026-12-12 の再試験では、同じフェイルオーバーで `/health` の失敗は 0 件、`/db` は約 11 秒間の `500` 78 件だけになり、ECS のタスク入れ替えも起きなかった（ALB のターゲット 5xx にも 78 件が記録された）。詳細は [04 §7](reports/step7/04-障害試験-RDSフェイルオーバー.md)。
- **学び**: 「`/health` は DB を見ない」だけでは不十分で、DB 待ちでスレッドを使い切らないことが前提になる。また「エラーが返る」障害と「応答が返らない」障害は別物で、後者は 5xx のアラームでは検知できない。外形監視が必要。

### 2026-12-11 | Step 7 | AZ 分断でも分断した AZ のタスクが healthy のまま残った

- **現象**: `private-app` サブネット（1c）を 5 分間分断したが、`describe-target-health` は 2 台とも `healthy` を返し続け、ECS はタスクを入れ替えなかった。一方、CloudWatch の `UnHealthyHostCount` は 1 だった。停止条件（ALB 5xx 率 > 50%）も作動しなかった。
- **原因**: NACL は同じサブネット内の通信をフィルタしない。ALB ノードとタスクが同じサブネットにいるため、同じ AZ の ALB ノードからのヘルスチェックは通った。API は ALB ノードごとの結果をまとめて返していると考えられる。エラーの多くは CloudFront 側で起きたため、ALB の 5xx を見る停止条件には現れなかった。
- **対応**: 試験前の予想どおりの結果として報告書に記録した。対策は [ADR-0010](adr/0010-health-check-depth-and-alb-subnet.md) で決めた（`/health` は浅いまま、ALB のサブネット分離は prod 構築前に実施）。
- **学び**: API とメトリクスで見え方が違うことがある。障害調査では両方を見る。FIS の停止条件は同じリージョンのアラームしか使えないので、CloudFront 起点の障害には `duration` の自動復元が唯一の安全装置になる。

### 2026-12-11 | Step 7 | k6 の probe を止めたつもりが動き続けていた

- **現象**: 実験 1 の probe が実験 3 の途中まで、実験 3 の probe が実験 2 の途中まで動き続け、その区間は想定の 2 倍（20 rps）の負荷になっていた。
- **原因**: 実行スクリプトが k6 を起動したシェルだけを止めていて、k6 本体のプロセスが残っていた。
- **対応**: データは捨てずに、各報告書の試験条件に注記した。集計は本来の probe 1 本分だけで行った。次回からは `-e DURATION` で実験ごとに終了時刻を決め、実験の前に `pgrep k6` で残っていないことを確認する。
- **学び**: 試験条件がずれたときは、隠さず注記して、影響を受けた区間を明示する。報告書の信頼性はそこで決まる。

### 2026-12-12 | Step 8 | Cost Explorer で `Env` タグ別に見たら全額「タグなし」だった

- **現象**: `get-cost-and-usage` を `Type=TAG,Key=Env` で分けると、12 月分 $2.93 がすべて `Env$`（タグなし）の 1 グループになった。リソースには `default_tags` で `Env = "dev"` が付いている。
- **原因**: ユーザー定義タグは、Billing で「コスト配分タグ」として有効化しないと Cost Explorer の集計に使われない。`aws ce list-cost-allocation-tags` で見ると `Env`、`Project`、`Layer`、`ManagedBy` はすべて `Inactive` だった。
- **対応**: 今回は dev と prod をアカウントで分けているので、`LINKED_ACCOUNT` で集計して環境別の数字を出した。`bootstrap/management` に `aws_ce_cost_allocation_tag` を追加した（有効化以降の分から反映）。
- **学び**: タグを付けることと、請求で使えるようにすることは別の作業。コスト配分タグは最初に有効化しておかないと、過去分を後から分けられない（バックフィル申請は可能）。
