"""Offline unit tests plus Qdrant integration with deterministic fake embeddings."""

import hashlib
import math
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from app.config import VECTOR_SIZE, Settings
from ingestion.ingest import (
    calibrate,
    document_files,
    encode,
    index_documents,
    open_client,
    retrieve,
    split_document,
    stable_ids,
    validate_text,
)


class FakeTokenizer:
    def encode(self, text, add_special_tokens=False, truncation=False):
        return SimpleNamespace(ids=text.split() + (["[CLS]", "[SEP]"] if add_special_tokens else []))


class FakeArray(list):
    def tolist(self):
        return list(self)


class FakeModel:
    tokenizer = FakeTokenizer()
    max_seq_length = 256

    def encode(self, texts, **kwargs):
        rows = FakeArray()
        for text in texts:
            vector = [0.0] * VECTOR_SIZE
            for word in text.lower().split():
                index = int(hashlib.sha256(word.encode()).hexdigest(), 16) % VECTOR_SIZE
                vector[index] += 1
            norm = math.sqrt(sum(value * value for value in vector))
            rows.append([value / norm for value in vector])
        return rows


class UnitTests(unittest.TestCase):
    def test_overlapping_source_excerpts(self):
        words = [str(i) for i in range(370)]
        text = " ".join(words)
        excerpts = list(split_document(text, FakeTokenizer()))
        self.assertEqual([item.split() for item in excerpts],
                         [words[:200], words[160:360], words[320:]])
        self.assertTrue(all(item in text for item in excerpts))

    def test_blank_and_unicode(self):
        self.assertEqual(list(split_document("  ", FakeTokenizer())), [])
        text = "मराठी docs\n\nCheck logs"
        self.assertEqual(list(split_document(text, FakeTokenizer())), [text])

    def test_ids_stable_and_unique(self):
        self.assertEqual(stable_ids("docker.md", 0), stable_ids("docker.md", 0))
        self.assertNotEqual(stable_ids("docker.md", 0)[1], stable_ids("docker.md", 1)[1])

    def test_token_limit_includes_special_tokens(self):
        validate_text(FakeModel(), "word " * 254)
        with self.assertRaises(ValueError):
            validate_text(FakeModel(), "word " * 255)
        with self.assertRaises(ValueError):
            validate_text(FakeModel(), "word " * 201, chunk=True)

    def test_embedding_validation(self):
        self.assertEqual(len(encode(FakeModel(), ["docker"], 1)[0]), VECTOR_SIZE)
        with patch.object(FakeModel, "encode", return_value=FakeArray([[0.0] * VECTOR_SIZE])):
            with self.assertRaises(RuntimeError):
                encode(FakeModel(), ["docker"], 1)

    def test_calibrate_clear_separation(self):
        result = calibrate([
            {"expected_source": "a.md", "relevant_score": 0.7, "top_score": 0.8},
            {"expected_source": None, "relevant_score": None, "top_score": 0.3},
        ])
        self.assertEqual(result["status"], "calibrated")
        self.assertEqual(result["threshold"], 0.5)

    def test_calibrate_rejects_overlapping_scores(self):
        result = calibrate([
            {"expected_source": "a.md", "relevant_score": 0.4, "top_score": 0.5},
            {"expected_source": None, "relevant_score": None, "top_score": 0.5},
        ])
        self.assertIsNone(result["threshold"])

    def test_calibrate_rejects_missing_relevant_source(self):
        result = calibrate([
            {"expected_source": "a.md", "relevant_score": None, "top_score": 0.8},
            {"expected_source": None, "relevant_score": None, "top_score": 0.3},
        ])
        self.assertEqual(result["status"], "not_calibrated")
        self.assertEqual(result["recall_at_5"], 0)

    def test_server_needs_key_and_valid_threshold(self):
        with self.assertRaises(ValueError):
            Settings(qdrant_url="http://127.0.0.1:6333")
        with self.assertRaises(ValueError):
            Settings(similarity_threshold=1.1)
        with self.assertRaises(ValueError):
            Settings(similarity_threshold=float("nan"))

    def test_file_allowlist_empty_and_oversized(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "secret.env").write_text("not indexed")
            with self.assertRaises(ValueError):
                document_files(root)
            (root / "docker.md").write_text("docker")
            self.assertEqual([p.name for p in document_files(root)], ["docker.md"])
            (root / "huge.txt").write_bytes(b"x" * 1_000_001)
            with self.assertRaises(ValueError):
                document_files(root)

    def test_persistent_index_reconciliation(self):
        # Real Qdrant and local splitter, fake deterministic embeddings.
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            docs = root / "docs"
            docs.mkdir()
            (docs / "docker.md").write_text("docker logs inspect container")
            (docs / "linux.txt").write_text("linux disk usage")
            settings = Settings(docs_dir=docs, local_path=root / "qdrant")
            model = FakeModel()
            client = open_client(settings)
            try:
                first = index_documents(client, settings, model)
                self.assertEqual(first["chunks"], 2)
                second = index_documents(client, settings, model)
                self.assertEqual(second["new"], 0)
                self.assertEqual(second["existing"], 2)
                hits = retrieve(client, settings, model, "docker logs inspect container")
                self.assertEqual(hits[0]["source"], "docker.md")
                (docs / "linux.txt").unlink()
                (docs / "docker.md").write_text("docker inspect container metadata")
                third = index_documents(client, settings, model)
                self.assertEqual(third["removed"], 1)
                self.assertEqual(third["chunks"], 1)
            finally:
                client.close()
            reopened = open_client(settings)
            try:
                hits = retrieve(reopened, settings, model, "docker inspect container metadata")
                self.assertEqual(len(hits), 1)
                self.assertIn("metadata", hits[0]["text"])
            finally:
                reopened.close()
