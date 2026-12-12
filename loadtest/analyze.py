#!/usr/bin/env python3
"""k6 の CSV 出力（--out csv=...）から障害試験報告書用の数字を出す。

使い方:
    python3 analyze.py results/probe-ecs.csv
    python3 analyze.py results/probe-ecs.csv --inject 2026-12-12T10:05:00+09:00 --bucket 5

出力:
    - エンドポイント別のリクエスト数・失敗数・失敗率
    - 最初の失敗時刻 / 最後の失敗時刻（= 実測の影響時間）
    - --inject を渡すと「注入から最初の失敗まで」「注入から最後の失敗まで」の秒数
    - --bucket 秒ごとの成功 / 失敗タイムライン（失敗のある区間の前後だけ）

成功判定: GET は 200、POST は 201。status 0（タイムアウト・接続失敗）も失敗扱い。
"""
import argparse
import csv
import sys
from collections import defaultdict
from datetime import datetime, timedelta, timezone

JST = timezone(timedelta(hours=9))


def parse_args():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("csv", help="k6 --out csv で出したファイル")
    p.add_argument("--inject", help="障害注入時刻（ISO 8601、例 2026-12-12T10:05:00+09:00）")
    p.add_argument("--bucket", type=int, default=5, help="タイムラインの刻み秒（既定 5）")
    return p.parse_args()


def is_ok(method, status):
    if method == "POST":
        return status == 201
    return status == 200


def fmt(ts):
    return datetime.fromtimestamp(ts, JST).strftime("%H:%M:%S")


def main():
    args = parse_args()
    reqs = []  # (ts, name, ok, status)
    with open(args.csv, newline="") as f:
        for row in csv.DictReader(f):
            if row.get("metric_name") != "http_reqs":
                continue
            status = int(row.get("status") or 0)
            method = row.get("method", "")
            name = row.get("name") or f"{method} {row.get('url', '')}"
            reqs.append((int(row["timestamp"]), name, is_ok(method, status), status))

    if not reqs:
        sys.exit("http_reqs の行がない。--out csv=... で出したファイルか確認する。")

    reqs.sort()
    start, end = reqs[0][0], reqs[-1][0]
    print(f"計測期間: {fmt(start)} 〜 {fmt(end)} JST（{end - start} 秒、{len(reqs)} リクエスト）\n")

    by_name = defaultdict(lambda: [0, 0, defaultdict(int)])
    for _, name, ok, status in reqs:
        by_name[name][0] += 1
        if not ok:
            by_name[name][1] += 1
            by_name[name][2][status] += 1

    print("| エンドポイント | リクエスト数 | 失敗数 | 失敗率 | 失敗時のステータス |")
    print("| :--- | ---: | ---: | ---: | :--- |")
    for name, (total, failed, codes) in sorted(by_name.items()):
        code_str = ", ".join(f"{c}×{n}" for c, n in sorted(codes.items())) or "-"
        print(f"| {name} | {total} | {failed} | {100 * failed / total:.2f}% | {code_str} |")

    fails = [r for r in reqs if not r[2]]
    print()
    if not fails:
        print("失敗リクエストなし。")
        return

    first, last = fails[0][0], fails[-1][0]
    print(f"最初の失敗: {fmt(first)} JST")
    print(f"最後の失敗: {fmt(last)} JST（影響時間 約 {last - first} 秒）")

    if args.inject:
        inject = int(datetime.fromisoformat(args.inject).timestamp())
        print(f"注入 → 最初の失敗: {first - inject:+d} 秒")
        print(f"注入 → 最後の失敗（= 利用者から見た復旧）: {last - inject:+d} 秒")

    # タイムライン：失敗のある区間とその前後 1 区間だけ表示
    b = args.bucket
    buckets = defaultdict(lambda: [0, 0])
    for ts, _, ok, _ in reqs:
        key = ts - ts % b
        buckets[key][0 if ok else 1] += 1
    keys = sorted(buckets)
    show = set()
    for i, k in enumerate(keys):
        if buckets[k][1]:
            show.update(keys[max(0, i - 1): i + 2])

    print(f"\n{b} 秒ごとのタイムライン（失敗のある区間の前後のみ）")
    print("| 時刻 (JST) | 成功 | 失敗 |")
    print("| :--- | ---: | ---: |")
    prev = None
    for k in keys:
        if k not in show:
            continue
        if prev is not None and k - prev > b:
            print("| … | | |")
        ok_n, ng_n = buckets[k]
        print(f"| {fmt(k)} | {ok_n} | {ng_n} |")
        prev = k


if __name__ == "__main__":
    main()
