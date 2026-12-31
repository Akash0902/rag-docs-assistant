# Persistent development with Docker Compose

Use the existing working Compose .env with APP_API_KEY, GROQ_API_KEY and RAG_SIMILARITY_THRESHOLD. Add CHAT_ACCESS_KEY and NOVA_DB_PASSWORD using different random hex strings. Run this command twice to generate them locally. Keep .env untracked.

```powershell
py -3.12 -c "import secrets; print(secrets.token_hex(32))"
```

Save the values to .env first, then run the following from the repository root.

```powershell
docker compose -f compose.yaml -f compose.nova.yaml up -d --build
```

Open http://127.0.0.1:8501 and register with CHAT_ACCESS_KEY. PostgreSQL uses the nova-history volume. Keep that volume on shutdown. Back it up before changes. For existing installations, switching to PostgreSQL starts an empty workspace. This overlay does not migrate SQLite data.
