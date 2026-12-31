"""Exercise the HTTP client against real FastAPI routes with an offline model double."""
import json
import os
import unittest
from contextlib import contextmanager
from unittest.mock import patch

import httpx
from fastapi.testclient import TestClient

from app.api import GroqProvider, Runtime, create_app
from legacy.chat import ask


class ApplicationTests(unittest.TestCase):
    def test_chat_to_api_and_metrics(self):
        def upstream(request):
            reply = json.dumps({"passages": [{"chunk_id": "abc", "quote": "Use df."}]})
            return httpx.Response(200, json={
                "choices": [{"message": {"content": reply}}],
                "usage": {"prompt_tokens": 12, "completion_tokens": 8},
            })

        def search(question):
            return [{"chunk_id": "abc", "source": "linux.md", "text": "Use df.", "score": 0.8}]

        @contextmanager
        def factory():
            with httpx.Client(transport=httpx.MockTransport(upstream)) as client:
                yield Runtime("test-key", 0.25, search, GroqProvider(client, "offline"))

        with patch.dict(os.environ, {"GROQ_PROMPT_USD_PER_MILLION": "1",
                                     "GROQ_COMPLETION_USD_PER_MILLION": "2"}):
            with TestClient(create_app(factory)) as client:
                self.assertEqual(client.get("/", follow_redirects=False).headers["location"], "/docs")
                answer = ask("Disk usage?", "test-key", client)
                self.assertEqual(answer["citations"][0]["source"], "linux.md")
                metrics = client.get("/metrics").text
                self.assertIn('rag_tokens_total{kind="prompt"} 12', metrics)
                self.assertIn("rag_request_seconds_count 1", metrics)
                self.assertIn("rag_estimated_cost_usd_total", metrics)
                self.assertNotIn("test-key", metrics)
                self.assertNotIn("Disk usage?", metrics)
