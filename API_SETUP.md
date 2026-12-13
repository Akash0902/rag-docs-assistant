# FastAPI operations

Run scripts/setup.py as described in README.md. Your local .env should contain these settings.

```dotenv
RAG_SIMILARITY_THRESHOLD=0.251786
APP_API_KEY=<generated local service key>
GROQ_API_KEY=<your Groq API key>
```

The default Groq model is openai/gpt-oss-20b. Your account must have access. Eligible requests send the question and up to five qualifying document excerpts to Groq. Use documents and questions you authorize for that service. Keep credentials private.

```cmd
uv run --locked --all-extras python -m uvicorn app.api:app --host 127.0.0.1 --port 8000
```

Run one worker for embedded Qdrant. Stop the server with Ctrl+C before running ingestion or opening the local collection from another process. Restart after ingesting. Startup checks the collection shape, index signatures and presence of indexed points.

## Try both answer paths

Open http://127.0.0.1:8000/docs in your browser. Click Authorize, enter the local APP_API_KEY, then open POST /ask, click Try it out, paste a body below and click Execute.

```json
{"question":"How do I troubleshoot Kubernetes CrashLoopBackOff?"}
```

Expect status answered and numbered passages. Each citation includes the source filename, chunk ID, exact quote and similarity score. The model selects verbatim evidence. The server checks each quote and cited ID and builds the response from the indexed text. Relevance still depends on retrieval and model selection. Ask an in-domain near miss such as 'Who is our designated Kubernetes on-call engineer this Friday?' and review whether the evidence supports a response.

```json
{"question":"How do I bake a chocolate cake?"}
```

With your sample corpus and threshold, expect insufficient_context and an empty citation list. Requests with zero qualifying hits skip the external call. A provider refusal or unsupported quote also gives insufficient_context. Malformed provider output yields HTTP 502. The server does not execute commands from questions or passages.

## Operations

GET /health returns ready after startup. It does not test the external Groq account. The local service key is required for POST /ask. This single-worker demo limits authenticated requests to 10 per rolling minute across that key. A 401 means check the local key, 422 means check the question, and 429 means wait before retrying. A 502 can indicate provider rejection (including invalid Groq credentials or insufficient model access) or unusable output. A 503 indicates unavailable retrieval or provider rate limiting. A 504 means the provider timed out. Provider errors omit raw upstream text.

Tests use a simulated provider and retrieval results. Confirm the first live cited answer in Swagger UI to verify Windows, Groq account access and the stored ONNX index together.
