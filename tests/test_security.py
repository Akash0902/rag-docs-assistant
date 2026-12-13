import unittest

from app.api import grounded_answer
from app.config import ConfigurationError, Settings

HITS = [{"chunk_id": "id", "score": 0.9, "source": "source.md", "text": "Verified."}]


class EvidenceChecks(unittest.TestCase):
    def test_mixed_citations_reject_whole_response(self):
        raw = '{"passages":[{"chunk_id":"id","quote":"Verified."},{"chunk_id":"x","quote":"fake"}]}'
        self.assertEqual(grounded_answer(raw, HITS).status, "insufficient_context")

    def test_empty_quote(self):
        raw = '{"passages":[{"chunk_id":"id","quote":"   "}]}'
        self.assertFalse(grounded_answer(raw, HITS).citations)

    def test_embedded_credentials_rejected(self):
        with self.assertRaises(ConfigurationError):
            Settings(qdrant_url="https://user:pass@example.org", qdrant_api_key="test")
