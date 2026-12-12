# 負荷試験・障害試験用 k6 スクリプト

| ファイル | 用途 |
| :--- | :--- |
| `stages.js` | 階段状に負荷を上げる負荷試験（10 → 30 → 60 VU、約 15 分） |
| `probe.js` | 障害試験中にバックグラウンドで流す定常リクエスト（`/health` と `POST /db` を各 5 rps） |
| `analyze.py` | k6 の CSV から失敗数・失敗率・最初 / 最後の失敗時刻・注入からの経過秒を集計（報告書に貼れる Markdown 表） |

## 前提

- WAF のレートリミット（既定 1000 回 / 5 分 / IP）は、負荷試験・障害試験（probe.js も 5 分で 3000 リクエスト）の前に一時的に引き上げる（`-var waf_rate_limit=100000`）。試験後は既定値に戻す。
- 試験条件（送信元 IP、WAF 設定、タスク数）は報告書に記載する。

## 実行例

```
k6 run --out csv=results/stages.csv stages.js
k6 run -e DURATION=10m --out csv=results/probe-ecs.csv probe.js
python3 analyze.py results/probe-ecs.csv --inject 2026-12-12T10:05:00+09:00
```

`results/` は Git 管理外。
