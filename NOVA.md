# Nova AI

This update goes on the working ngrok version of rag-docs-assistant. Keep the rest of your repository. It depends on the existing ONNX index, API configuration and metrics modules, Qdrant, K3s manifests, ngrok scripts and GitHub workflow. Neither the older GenAI patch nor install.py is required. The Docker chat target serves React at port 8501. The old chat.py entry point still runs Streamlit.

## Preview on feature

Use PowerShell. Stop if a command fails. Start with a clean working tree and save any local changes before copying. Download nova-ai.zip to Downloads.

```powershell
Set-Location D:\rag-docs-assistant
git switch feature
git pull --ff-only origin feature
git status --short
```

If status is empty, confirm scripts/ngrok.sh exists and that your current preview works. The following command replaces matching paths including Dockerfile, Dockerfile.dockerignore, app/api.py, tests/test_api.py, scripts/verify.sh, scripts/links.sh and monitoring/grafana/dashboard.json. If you customized these files, extract separately and compare first.

```powershell
Expand-Archive -LiteralPath "$HOME\Downloads\nova-ai.zip" -DestinationPath . -Force
git add -- Dockerfile Dockerfile.dockerignore app/api.py tests/test_api.py tests/test_nova.py scripts/verify.sh scripts/links.sh monitoring/grafana/dashboard.json nova_server.py compose.nova.yaml NOVA.md web
git diff --cached --stat
git diff --cached --check
```

Review staged paths and changes before pushing. Keep AWS provisioning and deployment disabled for the preview. The existing workflow matches the exact commit message below.

```powershell
git commit -m "verify-k3s"
git push origin feature
```

The push run publishes images. An open pull request may also run checks. Look for Open Nova AI in the push run summary while K3s live checks is active. Keep the existing NGROK_AUTHTOKEN, PREVIEW_GROQ_KEY, PREVIEW_CHAT_KEY and PREVIEW_WEB_PASSWORD secrets. Never commit secrets.

1. Open https://same-late-chill.ngrok-free.dev/ and use preview and the value of PREVIEW_WEB_PASSWORD at the browser prompt.
2. Choose a username and a unique test password of at least 10 characters. For Chat access key use the value of PREVIEW_CHAT_KEY. Never enter a Groq or ngrok token.
3. Ask a general question, then a follow-up. Try a Kubernetes question and attach a short non-sensitive text file. Reload and reopen the chat. Sign out and back in within the same run.
4. Open /prometheus/targets and check rag-api. Open /grafana/d/rag-docs/nova-ai for request rate, latency, errors, tokens, estimated cost and response statuses. Metrics need scrapes and traffic. Cost needs configured rates and may be inaccurate when switching models.
5. The preview lasts up to 15 minutes. SQLite lives inside the chat container. Accounts and history disappear when the container is replaced. The same hostname can be used on later runs.

## Persistent development with Docker Compose

Use the existing working Compose .env with APP_API_KEY, GROQ_API_KEY and RAG_SIMILARITY_THRESHOLD. Add CHAT_ACCESS_KEY and NOVA_DB_PASSWORD using different random hex strings. Run this command twice to generate them locally. Keep .env untracked.

```powershell
py -3.12 -c "import secrets; print(secrets.token_hex(32))"
docker compose -f compose.yaml -f compose.nova.yaml up -d --build
```

Generate both values and edit .env before running Compose. Open http://127.0.0.1:8501 and register with CHAT_ACCESS_KEY. PostgreSQL uses the nova-history volume. Keep that volume on shutdown. Back it up before changes. For existing installations, switching to PostgreSQL starts an empty workspace. This overlay does not migrate SQLite data.

## Design and limits

- The browser uses same-origin /nova routes. FastAPI authenticates with an HttpOnly session cookie and stores password hashes and revocable sessions. The browser never needs the model key. The preview gateway has its own password. Signing out of Nova ends the app session only.
- Chat streams newline-delimited JSON through the backend. The default /ask contract still uses document-only answers. Nova uses general chat with optional matching DevOps passages. The model sees up to three previous exchanges, with past answers shortened to 2,400 characters. Each chat supports 100 replies.
- This is a single trusted workspace. All admitted users can ask about the shared document collection. Per-user access controls apply to conversations. Use sample documents only. Questions, recent turns, matching passages and extracted text go to Groq. History includes answers, questions and attachment names. File contents may appear in replies.
- One file per prompt, up to 5 MB and 16,000 extracted characters. Text PDFs up to 60 pages, DOCX, TXT, MD, CSV, log, Python and JSON. No OCR, vision, web search or image generation. Reattach for detailed follow-ups. Browser speech support varies and may involve browser services.
- For development, run uv sync --locked --all-extras and uv run --locked python -m pytest -q at the root. In web run npm ci and npm run build with Node 24. Run the existing API on port 8000 and set APP_API_KEY and CHAT_ACCESS_KEY in the server environment before launching uv run --locked python -m uvicorn nova_server:app --port 8501. Set NOVA_DB to a writable local file outside the repository on Windows. Use Compose for PostgreSQL.
- Before public rollout, add individual invitations, account recovery, per-user usage limits, data retention controls, database backups and model budget alerts. Keep monitoring behind authentication.
