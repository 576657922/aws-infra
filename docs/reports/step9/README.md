# Step 9 デモ: 障害注入 → 通知 → 自動復旧

- 実施日: 2026-12-12（環境構築 19:07:50〜19:22:57、削除 19:43:35〜19:56:32 JST）
- 対象: dev 環境（`terraform/envs/dev`、NAT 1 台・RDS シングル AZ、ECS タスク 2 つ＝`ap-northeast-1a` / `ap-northeast-1c` に 1 つずつ）
- 実験: Step 7 の実験 3「単一 AZ の分断」と同じ FIS テンプレート（`aws:network:disrupt-connectivity`、`pf-dev-app-apne1-az1`＝`ap-northeast-1c` の private-app サブネット、`scope = all`、5 分間）
- FIS 実験 ID: `EXPp6Q6oi9x9H1CFyc`（アクション実行 19:26:06.1〜19:31:07.3 JST）
- 計測: k6 `probe.js`（`/health` と `POST /db` を各 5 rps、タイムアウト 10 秒）、`curl /health` を 2 秒ごと（タイムアウト 5 秒）、CloudWatch アラーム履歴、Slack `#aws-alerts-dev`
- 動画: `demo.mp4`（1920×1080、約 2 分 30 秒）。ファイルはリポジトリに含めず、GitHub の添付として公開: https://github.com/user-attachments/assets/ea76696e-6d6a-4466-9092-b8fbcdcbb867

![デモ動画の 1 コマ（ALARM 受信直後）](demo-frame.png)

## 1. 目的

ポートフォリオの説明用に、次の流れを 1 本の短い動画で見せる。

1. AWS FIS で 1 つの AZ のアプリ用サブネットを分断する
2. 利用者側（`/health`）で一時的な失敗が出る
3. ALB が健全な AZ のタスクだけに振り分け、サービスが自動で戻る
4. CloudWatch アラームが SNS → Amazon Q Developer（旧 AWS Chatbot）経由で Slack に届く
5. FIS が 5 分で自動復元し、アラームが `OK` に戻って Slack にも届く

## 2. 手順

```
cd terraform/envs/dev
AWS_PROFILE=dev terraform apply -var enable_reachability_check=false -var initial_image_tag=3204ad7 -var waf_rate_limit=100000
```

1. 構築後、`/health` と `/db` が 200、`pf-dev-*` のアラーム 12 個がすべて `OK` であることを確認
2. k6 の探針を起動（`k6 run -e DURATION=18m --out csv=... probe.js`、18 分で自動終了。終了後にプロセスが残っていないことを確認）
3. `curl /health` の 2 秒ごとの記録と、CloudWatch のメトリクス画像の取得を開始
4. 約 1 分後に FIS 実験を開始（`aws fis start-experiment --experiment-template-id <terraform output の az_disrupt>`）
5. アラームの `ALARM` → `OK` を確認し、Slack の通知を撮影
6. `terraform destroy`（apply と同じ `-var`）。NAT Gateway・RDS・ALB・EIP・ECS・CloudFront・FIS テンプレート・`pf-dev-*` アラームが残っていないことを確認

動画は、実測の CloudWatch グラフ（現在時刻までを表示）、Slack の画面、`curl` の記録を 1 画面に並べ、待ち時間を 2〜16 倍で早送りして作った。

## 3. タイムライン（JST）

| 時刻 | 経過 | できごと | 根拠 |
| :--- | ---: | :--- | :--- |
| 19:25:52 | — | `start-experiment` 実行 | 実行ログ |
| 19:26:06.1 | 0 秒 | FIS アクション開始（NACL 差し替え） | [`evidence/fis-experiment.json`](evidence/fis-experiment.json) |
| 19:26:07 | +1 秒 | `curl /health` が最初のタイムアウト（5 秒） | `curl` 記録 |
| 19:26:16 | +10 秒 | k6 の最初の失敗（タイムアウト 10 秒） | k6 CSV |
| 19:26 台 | — | ALB の `HTTPCode_ELB_5XX_Count` が 10 件 | CloudWatch |
| 19:26:57 頃 | +51 秒 | 連続した失敗が止まる（以降は 19:28:14 の `POST /db` 1 件、19:29:29 の `curl` 1 件のみ） | k6 CSV / `curl` 記録 |
| 19:30:36.6 | +4 分 30 秒 | `pf-dev-alb-unhealthy-hosts` が `ALARM` | [`evidence/alarm-history.txt`](evidence/alarm-history.txt) |
| 19:30:40 | +4 分 34 秒 | Slack に `ALARM` が届く（状態変化から約 4 秒） | Slack |
| 19:31:07.3 | +5 分 01 秒 | FIS アクション終了（NACL を元に戻す） | [`evidence/fis-experiment.json`](evidence/fis-experiment.json) |
| 19:34:36.6 | +8 分 30 秒 | アラームが `OK` に戻る | [`evidence/alarm-history.txt`](evidence/alarm-history.txt) |
| 19:34:41 | +8 分 35 秒 | Slack に `OK` が届く（状態変化から約 4.4 秒） | Slack |
| 19:43:03 | — | k6 終了（プロセスが残っていないことを確認） | k6 ログ |

## 4. 結果

| 項目 | 結果 |
| :--- | :--- |
| `GET /health` | 5,379 件中 108 件失敗（2.01%、すべてタイムアウト） |
| `POST /db` | 5,381 件中 93 件失敗（1.73%、すべてタイムアウト） |
| 利用者から見た影響 | 主に注入直後の約 50 秒。最後の失敗は 19:28:14（注入から 128 秒） |
| ALB の 5xx | ELB 5xx が 19:26 台に 10 件、ターゲット 5xx は 0 件 |
| 検知 | 注入から 4 分 30 秒後に `ALARM`、Slack 到達はその約 4 秒後 |
| 復旧の通知 | FIS 終了から約 3 分 30 秒後に `OK`、Slack 到達はその約 4.4 秒後 |

- 自動復旧は動いた。健全ホスト数は 2 → 1 に下がったが、残りの AZ のタスクで応答を続け、連続した失敗は約 50 秒で止まった。
- 通知経路（CloudWatch → SNS → Amazon Q Developer → Slack）は Step 7 と同じく約 4〜5 秒で届いた。
- 検知の遅さ（注入から 4 分 30 秒、利用者影響が収まった後）は Step 7 の主な発見と同じ傾向で、今回も再現した。
- Slack では、同じアラームの 2 回目以降の通知が最初のメッセージ（構築直後の初期 `OK`）のスレッド返信として届く。チャンネルの一覧だけを見ていると気づきにくい。

## 5. スクリーンショット

### CloudWatch

アラームのメトリクス（縦線は FIS 開始・`ALARM`・FIS 終了・`OK`）:

![UnHealthyHostCount とアラーム閾値](demo-alarm.png)

ALB の健全 / 非健全ホスト数:

![Healthy / UnHealthy hosts](demo-hosts.png)

ALB のリクエスト数と 5xx:

![Requests / 5xx](demo-requests.png)

### Slack `#aws-alerts-dev`

| `ALARM`（19:30:40 受信） | `OK`（19:34:41 受信） |
| :---: | :---: |
| ![Slack ALARM](slack-demo-alarm.png) | ![Slack OK](slack-demo-ok.png) |

### FIS 実験・アラーム履歴

AWS マネジメントコンソールにはサインインせず、CLI の出力を証跡にした。

- [`evidence/fis-experiment.json`](evidence/fis-experiment.json): `aws fis get-experiment` の結果（状態 `completed`、アクションの開始・終了時刻）
- [`evidence/alarm-history.txt`](evidence/alarm-history.txt): `pf-dev-alb-unhealthy-hosts` の状態変化履歴

## 6. 備考

- 録画は画面全体の録画ではなく、実測データ（CloudWatch のメトリクス画像、Slack の画面、`curl` の記録）から 1 コマずつ合成した。Slack の画面は受信後に撮ったもので、`ALARM` の場面では `ALARM` の部分だけを切り出している。
- コストは環境の稼働約 50 分（19:07〜19:56）分。
- 生データ（k6 CSV、`curl` 記録、フレーム画像）はリポジトリに含めない。
