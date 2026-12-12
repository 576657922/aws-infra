# ---------- Stage 1: ビルド（依存関係を入れる。最終イメージには残さない） ----------
FROM python:3.12-slim AS builder

WORKDIR /build

# 専用の venv に依存関係を入れ、ディレクトリごと実行イメージにコピーする
RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# ---------- Stage 2: 実行（必要なものだけ。イメージを小さく、攻撃面を小さく） ----------
FROM python:3.12-slim AS runtime

# Step 3 で ECS Exec からコンテナ内で ALB を確認するため curl を入れ、apt キャッシュはすぐ消す
RUN apt-get update \
    && apt-get install -y --no-install-recommends curl \
    && rm -rf /var/lib/apt/lists/*

# root 以外のユーザーで実行（セキュリティの基本）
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
