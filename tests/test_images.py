import base64
from collections import deque

import httpx
import pytest
from fastapi.testclient import TestClient

import nova_server as nova


@pytest.fixture
def browser(monkeypatch, tmp_path):
    monkeypatch.setattr(nova, "PG", None)
    monkeypatch.setattr(nova, "DB", str(tmp_path / "images.sqlite"))
    monkeypatch.setattr(nova, "INVITE", "test")
    monkeypatch.setattr(nova, "IMAGE_KEY", "fake")
    monkeypatch.setattr(nova, "attempts", deque())
    with TestClient(nova.app) as c:
        assert c.post("/nova/images", json={"prompt": "test"}).status_code == 403
        c.headers["x-nova"] = "1"
        assert c.post("/nova/images", json={"prompt": "test"}).status_code == 401
        assert c.post("/nova/login", json=dict(name="alice", invite="test",
                      register=True, password="testing-only")).is_success
        yield c


def test_private_images(browser, monkeypatch):
    raw = b"\x89PNG\r\n\x1a\nmock"

    def fake(url, **kwargs):
        assert url == "https://api.openai.com/v1/images/generations"
        assert kwargs["json"] == dict(model="gpt-image-2", prompt="moon", n=1, quality="low",
                                      size="1536x1024", output_format="png")
        return httpx.Response(200, request=httpx.Request("POST", url),
                              json={"data": [{"b64_json": base64.b64encode(raw).decode()}]})

    monkeypatch.setattr(httpx, "post", fake)
    c = browser
    result = c.post("/nova/images", json={"prompt": "moon", "size": "1536x1024"})
    assert result.is_success
    saved = result.json()
    chat = "/nova/chats/" + saved["id"]
    path = "/nova/images/" + saved["turns"][0]["picture"]
    assert c.get(path).content == raw
    assert c.get(path).headers["content-type"] == "image/png"
    assert c.post("/nova/login", json=dict(name="bob", password="testing-only",
                  register=True, invite="test")).is_success
    assert c.get(path).status_code == 404
    assert c.post("/nova/images", json={"prompt": "moon", "chat": saved["id"]}).status_code == 404
    c.delete(chat)
    assert c.post("/nova/login", json=dict(name="alice", password="testing-only")).is_success
    assert c.get(path).is_success
    c.delete(chat)
    assert c.get(path).status_code == 404


def test_image_limits(browser, monkeypatch):
    def reject(*args, **kwargs):
        return httpx.Response(401, request=httpx.Request("POST", args[0]), text="private error")

    monkeypatch.setattr(httpx, "post", reject)
    url = "/nova/images"
    assert browser.post(url, json={"prompt": "moon", "size": "invalid"}).status_code == 422
    monkeypatch.setattr(nova, "IMAGE_KEY", "")
    assert browser.post(url, json={"prompt": "moon"}).status_code == 503
    monkeypatch.setattr(nova, "IMAGE_KEY", "fake")
    for _ in range(5):
        res = browser.post(url, json={"prompt": "moon"})
        assert res.status_code == 502 and "private error" not in res.text
    assert browser.post(url, json={"prompt": "moon"}).status_code == 429
