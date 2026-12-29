import json
import time

import httpx
import pytest
from pydantic import ValidationError

from app.api import Ask, GroqProvider
from nova_server import Prompt


@pytest.mark.parametrize("model", [Prompt, Ask])
@pytest.mark.parametrize("bad", ["https://example.org/image", "data:image/jpeg;base64,YWJj",
                                 "data:image/jpeg;base64,??"])
def test_invalid_image(model, bad):
    with pytest.raises(ValidationError):
        model(question="Read this", image=bad)


def test_image_model():
    # Stub JPEG markers for testing transport without a real photograph.
    image = "data:image/jpeg;base64,/9j/2Q=="

    def stream(request):
        body = json.loads(request.content)
        assert body["model"] == "qwen/qwen3.8-27b"
        content = body["messages"][-1]["content"]
        assert content[0]["text"] == "Read this"
        assert content[1] == {"type": "image_url", "image_url": {"url": image}}
        return httpx.Response(200, text='data: {"choices":[{"delta":{"content":"OK"}}]}\n\ndata: [DONE]\n')

    with httpx.Client(transport=httpx.MockTransport(stream)) as client:
        model = GroqProvider(client, "default")
        req = Ask(question="Read this", image=image, mode="chat", stream=True)
        assert [json.loads(line) for line in model.events(req, [], time.monotonic())] == [
            {"text": "OK"}, {"done": True}]
