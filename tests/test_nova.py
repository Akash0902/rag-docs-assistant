import json
import time
from collections import deque
from contextlib import contextmanager

import httpx
from fastapi.testclient import TestClient

import nova_server as nova
from app.api import Ask, GroqProvider


def test_chat_accounts(tmp_path, monkeypatch):
    monkeypatch.setattr(nova, "PG", None)
    monkeypatch.setattr(nova, "DB", str(tmp_path / "test.db"))
    monkeypatch.setattr(nova, "INVITE", "test")
    monkeypatch.setattr(nova, "KEY", "test")
    monkeypatch.setattr(nova, "attempts", deque())

    @contextmanager
    def fake(*args, **kwargs):
        assert kwargs["json"]["stream"]
        yield httpx.Response(200, text='{"text":"Hello"}\n{"done":true}\n')

    monkeypatch.setattr(httpx, "stream", fake)
    with TestClient(nova.app) as c:
        assert c.get("/nova/chats").status_code == 401
        assert c.post("/nova/logout").status_code == 403
        c.headers["x-nova"] = "1"
        body = dict(name="alice", password="testing-only", register=True)
        assert c.post("/nova/login", json=body).status_code == 403
        body["invite"] = "test"
        assert c.post("/nova/login", json=body).status_code == 200
        res = c.post("/nova/respond", json={"question": "Hi"})
        key = json.loads(res.text.splitlines()[-1])["id"]
        path = f"/nova/chats/{key}"
        assert c.get(path).json()["turns"][0]["answer"] == "Hello"
        assert c.post("/nova/logout").is_success
        assert c.get(path).status_code == 401
        assert c.post("/nova/login", json={**body, "name": "bob"}).is_success
        assert c.get(path).status_code == 404
        assert c.patch(path, json={"title": "changed"}).status_code == 404
        c.delete(path)
        assert c.get("/nova/chats").json() == []
        assert c.post("/nova/login", json={**body, "register": False}).is_success
        assert c.get(path).json()["title"] == "Hi"


def test_stream():
    def completion(request):
        assert json.loads(request.content)["stream"]
        return httpx.Response(200, text='data: {"choices":[{"delta":{"content":"Hey"}}]}\n\ndata: [DONE]\n')

    with httpx.Client(transport=httpx.MockTransport(completion)) as client:
        provider = GroqProvider(client, "test")
        items = provider.events(Ask(question="Hey", mode="chat"), [], time.monotonic())
        assert [json.loads(i) for i in items] == [{"text": "Hey"}, {"done": True}]
