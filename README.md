# Nova AI

Nova combines a React chat workspace with FastAPI, Groq and optional retrieval from DevOps runbooks. Open **Nova.code-workspace** in VS Code for a compact Explorer. Open the folder directly to see the original client and local caches.

## Find the right code

| Task | Where to look |
| --- | --- |
| Edit the chat UI | [React](web/src/main.jsx) and [styles](web/src/style.css) |
| Change accounts, chat history or file handling | [Nova server](nova_server.py) |
| Change answers, retrieval or metrics | [API](app/api.py), [ingestion](ingestion/ingest.py) and [metrics](app/metrics.py) |
| Update indexed knowledge | [Runbooks](docs/) only. Ingestion scans Markdown and text recursively. Keep setup notes in guides/. |
| Check CI or temporary previews | [ngrok branch](.github/workflows/nova-ngrok.yml), [CI](.github/workflows/ci.yml), [preview](scripts/preview.sh) and [verification](scripts/verify.sh) |
| Change release routing | [Argo Rollouts chart](platform/chart/) and [router](platform/router.conf) |
| Manage infrastructure | [Terraform](infra/README.md), [Kubernetes](k8s/README.md) and [monitoring](monitoring/grafana/README.md) |
| Run the original Streamlit client | [Legacy instructions](guides/CHAT_SETUP.md). The client and original architecture diagrams live in legacy/. |

## Run Nova

For local development follow [Docker Compose with persistent history](guides/local.md). For a temporary GitHub Actions deployment follow [K3s and Argo CD](guides/preview.md). The preview workflow expects a push to feature or ngrok-blue-green-deployment with the exact commit message `verify-k3s`. It publishes images and opens a password-protected ngrok preview. Use test data only.

The two frontend images use the same commit and different release markers. The preview shares sessions, data and the API with the live frontend. Promotion changes which pods receive live traffic. The temporary cluster disappears when the job ends.

## Check changes locally

Use Python 3.12, uv and Node 24. Run from the repository root.

```powershell
uv sync --locked --all-extras
uv run --locked --all-extras ruff check .
uv run --locked --all-extras python -m pytest -q
npm --prefix web ci
npm --prefix web run build
```

For the original Windows API setup run `py -3.12 scripts/setup.py` and follow the [API guide](guides/API_SETUP.md). Keep .env, keys, chat databases and .rag-data outside version control. To share source from a reviewed commit use `git archive --format=zip -o ../nova-source.zip HEAD`.

## Architecture

```mermaid
flowchart LR
  Browser --> Gateway[ngrok and authenticated gateway]
  Gateway --> Live[nova-live]
  Gateway --> Preview[nova-preview]
  Live --> UI[React release pods]
  Preview --> UI
  Gateway --> Nova[Nova server]
  Nova --> DB[(Chat history)]
  Nova --> API[FastAPI]
  API --> Q[(Qdrant)]
  API --> Groq
  Prometheus --> API
  Grafana --> Prometheus
  Argo[Argo CD and Rollouts] -.-> Live
  Argo -.-> Preview
```

## Additional guides

[Workflow settings](guides/WORKFLOWS.md) · [EC2 Docker](guides/DOCKER_SETUP.md) · [EC2 K3s](guides/K3S.md) · [Optional images](guides/IMAGES.md) · [Original design notes](guides/DECISIONS.md)
