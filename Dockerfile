FROM node:24-bookworm-slim AS web
WORKDIR /build
COPY web/package*.json ./
RUN npm ci --no-audit --no-fund
COPY web/ ./
RUN npm run build

FROM ghcr.io/astral-sh/uv:0.13.13 AS uv
FROM python:3.12-slim-bookworm AS base
COPY --from=uv /uv /usr/local/bin/uv
WORKDIR /srv/app
ENV PATH="/srv/app/.venv/bin:$PATH" UV_PYTHON_DOWNLOADS=never UV_LINK_MODE=copy PYTHONUNBUFFERED=1
RUN groupadd --gid 10001 rag && useradd --uid 10001 --gid rag --create-home rag
COPY pyproject.toml uv.lock ./

FROM base AS api
RUN apt-get update && apt-get install -y --no-install-recommends libgomp1 && rm -rf /var/lib/apt/lists/*
RUN uv sync --locked --no-dev --extra backend
COPY app/ app/
COPY ingestion/ ingestion/
COPY docs/ docs/
COPY start-api.sh /usr/local/bin/start-api.sh
RUN sed -i 's/\r$//' /usr/local/bin/start-api.sh && mkdir -p /data /models && chown rag:rag /data /models
ENV HF_HOME=/models QDRANT_LOCAL_PATH=/data/qdrant
USER 10001:10001
CMD ["sh", "/usr/local/bin/start-api.sh"]

FROM base AS chat
RUN uv sync --locked --no-dev --extra backend && uv pip install --no-deps psycopg==3.3.11 psycopg-binary==3.3.11
COPY nova_server.py ./
COPY --from=web /build/dist ./web/dist
USER 10001:10001
CMD ["python", "-m", "uvicorn", "nova_server:app", "--host", "0.0.0.0", "--port", "8501", "--no-access-log"]
