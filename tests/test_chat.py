import json
import unittest
from unittest.mock import MagicMock, patch

import httpx

from legacy.chat import ChatError, ask, display_text, main, render, transcript

CITATION = {"source": "linux.md", "chunk_id": "linux-1", "quote": "Run df -h.", "score": 0.73}
ANSWER = {"status": "answered", "answer": "[1] Run df -h.", "citations": [CITATION]}


class ChatTests(unittest.TestCase):
    def send(self, handler):
        with httpx.Client(transport=httpx.MockTransport(handler)) as client:
            return ask("Check disk usage?", "local-test", client)

    def test_authenticated_exchange(self):
        def handler(request):
            self.assertEqual(str(request.url), "http://127.0.0.1:8000/ask")
            self.assertEqual(request.headers["X-API-Key"], "local-test")
            self.assertEqual(json.loads(request.content), {"question": "Check disk usage?"})
            return httpx.Response(200, json=ANSWER)
        self.assertEqual(self.send(handler), ANSWER)

    def test_refusal(self):
        result = dict(status="insufficient_context", answer="Insufficient evidence.", citations=[])
        self.assertEqual(self.send(lambda _: httpx.Response(200, json=result)), result)

    def test_bad_responses(self):
        for data in [None, {}, dict(ANSWER, citations=[]), dict(ANSWER, citations=[{}])]:
            with self.subTest(data=data), self.assertRaises(ChatError):
                self.send(lambda _: httpx.Response(200, json=data))

    def test_api_errors(self):
        for code in (401, 422, 429, 502, 503, 504):
            with self.subTest(code=code), self.assertRaises(ChatError) as caught:
                self.send(lambda _: httpx.Response(code, text="private upstream text"))
            self.assertNotIn("private", str(caught.exception))

    def test_unavailable_server(self):
        def offline(request):
            raise httpx.ConnectError("offline", request=request)
        with self.assertRaisesRegex(ChatError, "port 8000"):
            self.send(offline)

    def test_display_cited_answer(self):
        ui = MagicMock()
        render(ui, {"question": "Disk usage?", "reply": ANSWER})
        ui.expander.assert_called_once_with("View 1 source", expanded=False)
        markup = " ".join(call.args[0] for call in ui.markdown.call_args_list)
        for text in ("[1] Run df -h.", "linux.md", "Chunk linux-1", "0.730"):
            self.assertIn(text, markup)

    def test_display_insufficient_context(self):
        ui = MagicMock()
        reply = {"status": "insufficient_context", "answer": "Insufficient evidence.", "citations": []}
        render(ui, {"question": "Who is on call?", "reply": reply})
        ui.expander.assert_not_called()
        self.assertIn("Insufficient evidence.", ui.markdown.call_args.args[0])

    def test_content_is_escaped(self):
        ui = MagicMock()
        display_text(ui, "<b>Example</b> and `df -h`")
        markup = ui.markdown.call_args.args[0]
        self.assertIn("&lt;b&gt;", markup)
        self.assertIn("<code>df -h</code>", markup)

    def test_download_includes_sources(self):
        result = transcript([{"question": "Disk usage?", "reply": ANSWER}])
        self.assertIn("Disk usage?", result)
        self.assertIn("linux.md | linux-1 | 0.730", result)

    def test_starter_submits_once(self):
        ui = MagicMock()
        ui.session_state = {}
        ui.button.side_effect = [False, True, False, False, False]
        ui.columns.side_effect = lambda n: [MagicMock() for _ in range(n)]
        ui.chat_input.return_value = None
        with patch.dict("sys.modules", streamlit=ui), patch.dict("os.environ", APP_API_KEY="test"), \
                patch("legacy.chat.ask", return_value=ANSWER) as send:
            main()
            self.assertEqual(send.call_count, 1)
            self.assertIn("CrashLoopBackOff", send.call_args.args[0])
            self.assertEqual(len(ui.session_state["turns"]), 1)
