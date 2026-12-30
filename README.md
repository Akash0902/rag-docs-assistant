# Nova full stack with Argo CD

Start with [START-HERE.md](START-HERE.md) for the integrated React, FastAPI and K3s blue–green demo. The Streamlit instructions below describe the earlier local client. No installer is required.

# DevOps Docs Assistant

Ask about Docker, Linux, Kubernetes or GitHub Actions. Streamlit sends each question to FastAPI. MiniLM runs locally through ONNX Runtime and retrieves five candidate passages from Qdrant. Below the similarity threshold the API declines the question. Otherwise Groq selects evidence and the API checks the returned quotes and chunk IDs before displaying them.

![Step-by-step delivery and request paths](architecture/rag-docs-architecture.png)

The diagram records the original plan. The deployment code is included here. A successful cloud run still needs to be verified in your account.

## 1 • Run on Windows without Docker

Use a clean directory to keep your existing project intact. Open the extracted folder containing pyproject.toml in VS Code. Install Python 3.12 x64 and uv. In a new PowerShell terminal run the following.

```powershell
py -3.12 scripts\setup.py
notepad .env
```

Setup installs both extras with uv.lock, creates an APP_API_KEY if missing and saves the sample threshold in .env. Add a [Groq key](https://console.groq.com/keys) to GROQ_API_KEY for chat. Use a new APP_API_KEY if you previously shared it. Never commit .env. Shell variables override the file. Close an old terminal if it has stale settings.

```powershell
uv run --locked --all-extras python -m pytest -q
uv run --locked --all-extras python -m ingestion.ingest preflight
uv run --locked --all-extras python -m ingestion.ingest ingest
uv run --locked --all-extras python -m ingestion.ingest evaluate
uv run --locked --all-extras python -m ingestion.ingest search "How do I troubleshoot Kubernetes CrashLoopBackOff?"
uv run --locked --all-extras python -m uvicorn app.api:app --host 127.0.0.1 --port 8000
```

The first preflight downloads the pinned tokenizer and ONNX model. In a second terminal in the same folder start chat.

```powershell
uv run --locked --all-extras python -m streamlit run chat.py --server.address 127.0.0.1 --server.port 8501
```

Open [chat](http://127.0.0.1:8501), [API docs](http://127.0.0.1:8000/docs) or [health](http://127.0.0.1:8000/health). The API root redirects to Swagger UI. Restart only the last two commands on subsequent days. Embedded Qdrant needs exclusive access. Stop the API before reindexing or evaluating.

## 2 • Verify retrieval and answers

The supplied Windows run indexed 5 files into 18 chunks. Repeating ingest found 18 existing and 0 new. Recall@5 was 1.0 on the initial evaluation, with threshold 0.251786. This measures source retrieval on that small set. When changing docs, reingest, evaluate, check independent questions and update the threshold in .env and k8s/configmap.yaml as appropriate. Do not put operations guides or credentials in docs/. Eligible questions and excerpts go to Groq.

Ask about CrashLoopBackOff and inspect the quote from troubleshooting.md. Try a cake recipe and expect insufficient_context. See [API behavior](API_SETUP.md) and [chat controls](CHAT_SETUP.md).

## 3 • Deliver through GitHub

1. Create a private repository on main. Review the files before committing. Keep private documents out of a public registry because the API image contains docs/. Give Actions package write access for publishing.
2. [Bootstrap AWS and provision Ubuntu](infra/README.md). GitHub Actions runs Terraform from infra/. The EC2 host installs Docker at first boot. Review the plan and manually dispatch apply. EKS is optional and incurs additional charges.
3. [Run Compose on EC2](DOCKER_SETUP.md). Windows needs only SSH. Application CI runs tests, lint and a dependency audit, builds two images on main, scans with Trivy and publishes commit tags and digest references to GHCR.
4. [Deploy Kubernetes](k8s/README.md) using Minikube or EKS. After administrator setup, dispatch Deploy to EKS using the two digest references. Enable automatic releases only after a successful smoke test.
5. [Set up monitoring](monitoring/grafana/README.md) and verify the dashboard, alerts and rollback. See [design decisions](DECISIONS.md) and [file inventory](REPO_STRUCTURE.txt).

CloudFormation setup, account credentials, repository variables, DNS, hosted monitoring and first cluster access require operator configuration. No live credentials or cloud state are included.
