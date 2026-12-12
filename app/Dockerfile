# ---------- Stage 1: 构建阶段（装依赖，编完扔掉） ----------
FROM python:3.12-slim AS builder

WORKDIR /build

# 用独立 venv 装好依赖，后面直接整目录拷进运行镜像
RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# ---------- Stage 2: 运行阶段（只留成品，镜像小、攻击面小） ----------
FROM python:3.12-slim AS runtime

# 装 curl 方便 Step 3 用 ECS Exec 在容器内测内网 ALB，并立即清理 apt 缓存
RUN apt-get update \
    && apt-get install -y --no-install-recommends curl \
    && rm -rf /var/lib/apt/lists/*

# 非 root 用户运行（安全基线）
RUN useradd --create-home --shell /bin/sh appuser

WORKDIR /app
COPY --from=builder /opt/venv /opt/venv
COPY app.py .

ENV PATH="/opt/venv/bin:$PATH" \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

USER appuser
EXPOSE 8080

CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "2", "--threads", "4", "--keep-alive", "75", "--access-logfile", "-", "--error-logfile", "-", "app:app"]
