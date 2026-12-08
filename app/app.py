import logging
import os
import time
from flask import Flask, jsonify, request
import psycopg

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
logger = logging.getLogger(__name__)

app = Flask(__name__)

_table_ready = False


def get_db_conn():
    """建立到 RDS PostgreSQL 的短连接（短超时 + 强制 TLS）。"""
    return psycopg.connect(
        host=os.environ["DB_HOST"],
        port=int(os.environ.get("DB_PORT", "5432")),
        dbname=os.environ.get("DB_NAME", "app"),
        user=os.environ["DB_USER"],
        password=os.environ["DB_PASSWORD"],
        connect_timeout=3,
        sslmode=os.environ.get("DB_SSLMODE", "require"),
    )


def ensure_table():
    """启动时自动建表：dev 每天 destroy 重建后，空库无需手动初始化。"""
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
    """预留给 Step 12 坏版本演示用的故障开关。"""
    return os.environ.get("FAULT_DB_500", "false").lower() == "true"


# 启动时先尝试建表；若 DB 尚未就绪不阻止进程启动，保证 /health 可正常响应
try:
    if os.environ.get("DB_HOST"):
        ensure_table()
except Exception as exc:
    logger.warning("initial DB table setup deferred: %s", exc)


@app.get("/health")
def health():
    """纯健康检查：故意不碰数据库，避免 DB 抖动把整层 ECS 任务全部拉死。"""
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
