# ADR-0007: 入口は CloudFront ＋ VPC Origins ＋ WAF にし、ALB はパブリックに公開しない

- ステータス: 採用
- 日付: 2026-12-08
- 関連: Step 4、[ADR-0002 ネットワーク 3 層](0002-network-tiers.md)、[ADR-0005 ECS Fargate 選定](0005-compute-ecs-fargate-vs-ec2-eks-lambda.md)

## 背景

Step 3 で構築した internal ALB ＋ ECS on Fargate（`private-app`）に対し、インターネットから HTTPS（独自ドメイン `dev.chinnhouhou.com`）で安全にアクセスできる入口層が必要。要件は次のとおり。

- CloudFront・WAF をバイパスした ALB への直接攻撃を物理的に防ぐこと
- 既存のポートフォリオサイト（ルートドメイン `chinnhouhou.com`）に影響を与えず、AWS 側で DNS と無料証明書を自動管理すること
- `/health`・`/db` の動的 API が誤ってキャッシュされず、POST などの書き込みメソッドも通ること
- XSS やスキャン攻撃をエッジで遮断し、監査ログを残せること

## 料金（東京 + us-east-1、2026-12 時点オンデマンド概算）

| リソース | 単価目安 | 月額（常時稼働） / 運用方針 |
| :--- | :--- | :--- |
| Route 53 ホストゾーン（`dev.chinnhouhou.com`） | $0.50 / 月 | 常駐（`global/dev`） |
| ACM 証明書（`us-east-1`、DNS 検証） | 無料 | 常駐（`global/dev`） |
| CloudFront + VPC Origins | 無料枠（1 TB 転送・1,000 万リクエスト/月）内 | 検証規模では実質 $0（`envs/dev`） |
| AWS WAFv2（`CLOUDFRONT`、Web ACL + 4 ルール） | 約 $9.0 / 月（時間按分 約 $0.012/時間） | 毎日 `destroy` で最小化（`envs/dev`） |
| WAF CloudWatch Logs（`us-east-1`、7 日保持） | 従量（検証規模で < $0.01） | 毎日 `destroy`（`envs/dev`） |

## 決定

- **常駐層 `terraform/global/dev`** に `dev.chinnhouhou.com` の Route 53 ホストゾーンと `us-east-1` の ACM 証明書を配置し、親ドメイン（`chinnhouhou.com`）の DNS に 4 本の NS レコードを追加して **サブドメイン委任** を行う。
- **`terraform/modules/edge`** に以下を構築する（`aws` と `aws.us_east_1` の 2 プロバイダーを受け取る）：
  - **CloudFront VPC Origin** で東京リージョンの internal ALB へプライベート接続（`apne1-az1` / `apne1-az4` を使用し、未対応の `apne1-az3` は Step 1 時点で除外済み）。
  - `data "aws_security_group"` で **`group-name = "CloudFront-VPCOrigins-Service-SG"` ＋ `vpc-id`** を二重フィルタし、`depends_on = [aws_cloudfront_vpc_origin.alb]` で 1 回の `apply` で ALB の入口ルール（80 番のみ）を自動設定する。あわせて `module "ecs"` の `allow_ecs_to_alb` を `false` に閉じる。
  - **CloudFront ディストリビューション**：`viewer_protocol_policy = "redirect-to-https"`（`TLSv1.2_2021`）、`allowed_methods` で全 HTTP メソッド許可、キャッシュポリシーは AWS マネージドの **`CachingDisabled`**、オリジンリクエストポリシーは **`AllViewerExceptHostHeader`**。
  - **AWS WAFv2（`us-east-1`、`scope = CLOUDFRONT`）**：AWS マネージドルール 3 種（`AmazonIpReputationList`、`CommonRuleSet`、`KnownBadInputsRuleSet`）＋ 単一 IP レート制限（`1000 req / 5 min`）。ログは `us-east-1` の `aws-waf-logs-pf-dev`（7 日保持）へ出力。
  - **Route 53 エイリアスレコード（A / AAAA）** で `dev.chinnhouhou.com` を CloudFront へ紐づける。
- **CloudFront → internal ALB 区間** は Phase 1 では HTTP（80）とする。

## 理由

1. **バイパス不可のアーキテクチャ**: パブリック ALB を使う構成では、マネージドプレフィックスリストや独自ヘッダー検証を入れてもパブリック IP 自体が露出する。VPC Origins ＋ internal ALB なら ALB にパブリック IP がそもそも存在せず、攻撃面を根本から消せる。
2. **エッジでの遮断と TLS 終端**: WAF と DDoS 対策（AWS Shield Standard）をグローバルエッジで適用できるため、不正アクセスが東京 VPC へ到達しない。
3. **既存サイト無影響＋毎日 destroy との両立**: サブドメイン委任で `global/dev` にホストゾーンを常駐させたことで、ルートドメインの既存ポートフォリオサイトを一切止めず、かつ `envs/dev` を毎日作り直しても DNS レコードが自動更新される。
4. **CloudFront → ALB 間をまず HTTP にするトレードオフ**: VPC Origins の通信は AWS 内部ネットワークに閉じるため、Phase 1 では東京側 ALB の証明書管理・SNI 用 `Host` ヘッダー転送を省きシンプルさを優先した。

## 検討した選択肢

- **A. CloudFront ＋ VPC Origins ＋ internal ALB ＋ CloudFront WAF**（採用）
- **B. パブリック ALB ＋ Regional WAF（CloudFront なし）**: 構成は単純だが、ALB がインターネットに直接露出し、エッジでの TLS 終端や将来の静的コンテンツ配信・キャッシュ制御も使えない。
- **C. CloudFront ＋ パブリック ALB（カスタムヘッダー ＋ Managed Prefix List で制限）**: VPC Origins 登場以前の定番構成だが、ALB にパブリック IP が残り、独自ヘッダーのローテーション運用も増える。
- **D. CloudFront → internal ALB 間もエンドツーエンド HTTPS（443）**: セキュリティ強度はさらに上がるが、東京側 ALB への追加 ACM 証明書と `Host` ヘッダー転送設定が必要。コンプライアンス要件が厳格な本番案件では採用する。

## 再検討する条件

- 金融・個人情報保護などコンプライアンス要件で「VPC 内部区間も含めた全区間 TLS 暗号化」が必須になったとき（ALB に東京 ACM 証明書を付け、`origin_protocol_policy = "https-only"` へ切り替え）
- CloudFront のアクセスログ（S3 標準ログ / リアルタイムログ）を WAF ログとは別に長期保管・分析する必要が出たとき

## 結果・影響

- Step 4 の実機検証で以下を確認（証跡: `docs/reports/step4/`）：
  - `https://dev.chinnhouhou.com/health` が `HTTP/2 200`、`http://` が `301` で HTTPS リダイレクト
  - `POST /db`（`201`、`50.2 ms`）および連続 `GET /db`（`200`、`37.89 ms` / `21.14 ms`）ですべて `x-cache: Miss from cloudfront`
  - ローカル端末から internal ALB への直接 curl はタイムアウト（バイパス不可を確認）
  - `?q=<script>` の XSS テストが `HTTP/2 403` で遮断され、証明書発行から約 10 分後に飛来したフランス発信の自動脆弱性スキャン（`/@id/__vite-browser-external...`）も `AWSManagedRulesCommonRuleSet` によりエッジで自動 `BLOCK` された
- `data "aws_security_group"` に `depends_on` を付けているため、次回以降の `plan` では ALB 入口ルールが `(known after apply)` と表示される。

## 出典

- CloudFront VPC Origins 公式ドキュメント: https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-vpc-origins.html
- CloudFront マネージドキャッシュポリシー（CachingDisabled）: https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/using-managed-cache-policies.html
- AWS WAFv2 ログ出力設定（CloudWatch Logs 命名規約 `aws-waf-logs-`）: https://docs.aws.amazon.com/waf/latest/developerguide/logging-cw-logs.html
