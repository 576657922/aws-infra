import logging
import os
import time
from flask import Flask, jsonify, request
import psycopg

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
logger = logging.getLogger(__name__)

app = Flask(__name__)

_table_ready = False


# 应用侧的等待上限（Step 7 实验 2 的修复）。
# 切主时旧主库突然消失、不回任何包，没有这些设置的话，请求会一直等下去，
# 把 gunicorn 的线程全部占满，连不碰 DB 的 /health 也排不上队。
DB_STATEMENT_TIMEOUT_MS = int(os.environ.get("DB_STATEMENT_TIMEOUT_MS", "5000"))
DB_TCP_USER_TIMEOUT_MS = int(os.environ.get("DB_TCP_USER_TIMEOUT_MS", "5000"))


def get_db_conn():
    """建立到 RDS PostgreSQL 的短连接（短超时 + 强制 TLS）。"""
    return psycopg.connect(
        host=os.environ["DB_HOST"],
        port=int(os.environ.get("DB_PORT", "5432")),
        dbname=os.environ.get("DB_NAME", "app"),
        user=os.environ["DB_USER"],
        password=os.environ["DB_PASSWORD"],
        sslmode=os.environ.get("DB_SSLMODE", "require"),
        # ① 连接阶段：3 秒连不上就放弃
        connect_timeout=3,
        # ② 发出去的数据 5 秒没被对方确认，就判定连接已断（应用侧，对方消失也有效）
        tcp_user_timeout=DB_TCP_USER_TIMEOUT_MS,
        # ③ 连接上没动静时探测对方：空闲 3 秒开始，每 1 秒探一次，连续 2 次没回应就断
        keepalives=1,
        keepalives_idle=3,
        keepalives_interval=1,
        keepalives_count=2,
        # ④ 数据库侧：一条 SQL 超过 5 秒由数据库取消（DB 活着但很慢时有效）
        options=f"-c statement_timeout={DB_STATEMENT_TIMEOUT_MS}",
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
