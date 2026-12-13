#!/usr/bin/env bash
set -euo pipefail
k=(kubectl -n rag-docs)
"${k[@]}" exec deployment/chat -- python -c '
import os
import httpx
url = os.environ["RAG_API_ENDPOINT"]
with httpx.Client(timeout=60, trust_env=False) as client:
    request = {"question": "How do I bake a chocolate cake?"}
    assert client.post(url, json=request).status_code == 401
    response = client.post(url, json=request, headers={"X-API-Key": os.environ["APP_API_KEY"]})
    response.raise_for_status()
    assert response.json()["status"] == "insufficient_context"
    assert client.get("http://127.0.0.1:8501/_stcore/health").is_success
print("Authentication, refusal and Streamlit checks passed.")
'
"${k[@]}" exec deployment/api -- python -c '
import os
import httpx
url = os.environ["QDRANT_URL"] + "/collections"
headers = {"api-key": os.environ["QDRANT_API_KEY"]}
assert httpx.get(url).status_code in (401, 403)
assert httpx.get(url, headers=headers).is_success
assert httpx.get("http://127.0.0.1:8000/metrics").is_success
print("Private Qdrant and metrics checks passed.")
'
