#!/usr/bin/env bash
set -euo pipefail
curl -fsS --max-time 10 "${API_URL:-http://127.0.0.1:8000}/health" | jq -e '.status=="ready"'
curl -fsS --max-time 10 "${CHAT_URL:-http://127.0.0.1:8501}/_stcore/health"
