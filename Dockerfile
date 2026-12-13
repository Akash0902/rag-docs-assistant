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
RUN uv sync --locked --no-dev --extra frontend
COPY chat.py ./
USER 10001:10001
CMD ["python", "-m", "streamlit", "run", "chat.py", "--server.address=0.0.0.0", "--server.port=8501", "--browser.gatherUsageStats=false"]
