import logging
import os
import time
from flask import Flask, jsonify, request
import psycopg

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
logger = logging.getLogger(__name__)

app = Flask(__name__)

_table_ready = False


# アプリ側の待ち時間の上限（Step 7 実験 2 の改修）。
# フェイルオーバーで旧プライマリが応答なしに消えると、これらがない場合リクエストが待ち続け、
# gunicorn のスレッドがすべて埋まって、DB を使わない /health まで処理できなくなる。
DB_STATEMENT_TIMEOUT_MS = int(os.environ.get("DB_STATEMENT_TIMEOUT_MS", "5000"))
DB_TCP_USER_TIMEOUT_MS = int(os.environ.get("DB_TCP_USER_TIMEOUT_MS", "5000"))


def get_db_conn():
    """RDS PostgreSQL への短命な接続を作る（短いタイムアウト + TLS 必須）。"""
    return psycopg.connect(
        host=os.environ["DB_HOST"],
        port=int(os.environ.get("DB_PORT", "5432")),
        dbname=os.environ.get("DB_NAME", "app"),
        user=os.environ["DB_USER"],
        password=os.environ["DB_PASSWORD"],
        sslmode=os.environ.get("DB_SSLMODE", "require"),
        # ① 接続: 3 秒でつながらなければ諦める
        connect_timeout=3,
        # ② 送ったデータが 5 秒確認されなければ切断とみなす（クライアント側なので相手が消えても効く）
        tcp_user_timeout=DB_TCP_USER_TIMEOUT_MS,
        # ③ 無通信時の生存確認: 3 秒アイドルで開始し 1 秒ごとに確認、2 回応答がなければ切断
        keepalives=1,
        keepalives_idle=3,
        keepalives_interval=1,
        keepalives_count=2,
        # ④ DB 側: 1 つの SQL が 5 秒を超えたら DB が取り消す（DB は生きているが遅いときに効く）
        options=f"-c statement_timeout={DB_STATEMENT_TIMEOUT_MS}",
    )


def ensure_table():
    """起動時にテーブルを自動作成する（dev は毎日作り直すので手動の初期化を不要にする）。"""
    global _table_ready
    if _table_ready:
        return
    with get_db_conn() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS items (
                    id SERIAL PRIMARY KEY,
                    note TEXT NOT NULL,
                    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
                )
                """
            )
        conn.commit()
    _table_ready = True
    logger.info("items table initialized")


def is_fault_injected() -> bool:
    """Step 12 の不良バージョン実演用の障害スイッチ。"""
    return os.environ.get("FAULT_DB_500", "false").lower() == "true"


# 起動時にテーブル作成を試みる。DB がまだ準備できていなくてもプロセスは起動し、/health は応答できるようにする
try:
    if os.environ.get("DB_HOST"):
        ensure_table()
except Exception as exc:
    logger.warning("initial DB table setup deferred: %s", exc)


@app.get("/health")
def health():
    """ヘルスチェック専用。DB の不調で ECS タスクが全部 unhealthy にならないよう、あえて DB を見ない。"""
    return jsonify({"status": "ok", "env": os.environ.get("APP_ENV", "unknown")}), 200


@app.get("/db")
def db_read():
    if is_fault_injected():
        return jsonify({"ok": False, "error": "FAULT_DB_500 enabled"}), 500

    t0 = time.perf_counter()
    try:
        ensure_table()
        with get_db_conn() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT COUNT(*) FROM items")
                count = cur.fetchone()[0]
                cur.execute(
                    "SELECT id, note, created_at FROM items ORDER BY id DESC LIMIT 5"
                )
                rows = [
                    {"id": r[0], "note": r[1], "created_at": r[2].isoformat()}
                    for r in cur.fetchall()
                ]
        db_ms = round((time.perf_counter() - t0) * 1000, 2)
        return jsonify({"ok": True, "db_ms": db_ms, "count": count, "rows": rows}), 200
    except Exception as exc:
        db_ms = round((time.perf_counter() - t0) * 1000, 2)
        logger.error("GET /db failed (%sms): %s", db_ms, exc)
        return jsonify({"ok": False, "db_ms": db_ms, "error": str(exc)}), 500


@app.post("/db")
def db_write():
    if is_fault_injected():
        return jsonify({"ok": False, "error": "FAULT_DB_500 enabled"}), 500

    body = request.get_json(silent=True) or {}
    note = str(body.get("note", "ping"))[:200]

    t0 = time.perf_counter()
    try:
        ensure_table()
        with get_db_conn() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "INSERT INTO items (note) VALUES (%s) RETURNING id, created_at",
                    (note,),
                )
                row_id, created_at = cur.fetchone()
            conn.commit()
        db_ms = round((time.perf_counter() - t0) * 1000, 2)
        return (
            jsonify(
                {
                    "ok": True,
                    "db_ms": db_ms,
                    "id": row_id,
                    "note": note,
                    "created_at": created_at.isoformat(),
                }
            ),
            201,
        )
    except Exception as exc:
        db_ms = round((time.perf_counter() - t0) * 1000, 2)
        logger.error("POST /db failed (%sms): %s", db_ms, exc)
        return jsonify({"ok": False, "db_ms": db_ms, "error": str(exc)}), 500
