# DevOps Docs Assistant chat

Follow the local API guide first. The interface uses the existing local API and its APP_API_KEY. It reads the key on the server. Questions are independent, and chat history lives in the browser's Streamlit session. Clear chat removes the displayed session history.

## Windows PowerShell

Keep the API open on 127.0.0.1:8000. In a second PowerShell terminal run:

```powershell
cd D:\rag-docs-assistant
uv run --locked --extra backend --extra frontend python -m streamlit run legacy/chat.py --server.address 127.0.0.1 --server.port 8501
```

Open http://127.0.0.1:8501 and ask “How do I troubleshoot Kubernetes CrashLoopBackOff?” Click View sources beneath the answer to see the exact passage, filename, similarity score and chunk ID. Try “How do I bake a chocolate cake?” to exercise the insufficient-context response.

If the API needs restarting, run this in the first terminal. Use both extras in both terminals because the processes share one virtual environment.

```powershell
cd D:\rag-docs-assistant
uv run --locked --extra backend --extra frontend python -m uvicorn app.api:app --host 127.0.0.1 --port 8000
```

Keep RAG_SIMILARITY_THRESHOLD=0.251786, APP_API_KEY and GROQ_API_KEY configured in your project .env. If the rotated key exists only in the first terminal, put the current value in .env so both processes can use it. The API handles retrieval and contacts Groq for qualifying requests. The UI sends only the current question to the local API.

## Run checks

```powershell
uv run --locked --extra backend --extra frontend python -m pytest -q
```

## Chat controls

Click a suggested question to send it immediately. Use Expand sources in the sidebar to open citation details by default. Download conversation saves the current questions, answers and citations as plain text. New chat clears the current session history.
