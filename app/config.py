"""Shared, immutable defaults for ingestion and the API."""

from __future__ import annotations

import os
import re
from dataclasses import dataclass, field
from pathlib import Path
from urllib.parse import urlsplit

from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parents[1]
MODEL_NAME = "sentence-transformers/all-MiniLM-L6-v2"
MODEL_REVISION = "c9745ed1d9f207416be6d2e6f8de32d1f16199bf"
VECTOR_SIZE = 384
CHUNK_SIZE = 200
CHUNK_OVERLAP = 40
MODEL_LIMIT = 256
TOP_K = 5
GROQ_MODEL = "openai/gpt-oss-20b"


class ConfigurationError(ValueError):
    """Safe configuration validation message."""


def _path(name: str, default: str) -> Path:
    return (ROOT / os.getenv(name, default)).resolve()


@dataclass(frozen=True)
class Settings:
    docs_dir: Path = ROOT / "docs"
    local_path: Path = ROOT / ".rag-data" / "qdrant"
    qdrant_url: str = ""
    qdrant_api_key: str = field(default="", repr=False)
    collection: str = "devops_docs_onnx_v1"
    similarity_threshold: float | None = None
    batch_size: int = 32

    def __post_init__(self) -> None:
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", self.collection):
            raise ConfigurationError("Invalid Qdrant collection name.")
        if not 1 <= self.batch_size <= 128:
            raise ConfigurationError("RAG_BATCH_SIZE must be between 1 and 128.")
        if self.similarity_threshold is not None and not -1 <= self.similarity_threshold <= 1:
            raise ConfigurationError("RAG_SIMILARITY_THRESHOLD must be between -1 and 1.")
        if self.qdrant_url:
            parsed = urlsplit(self.qdrant_url)
            if (parsed.scheme not in {"http", "https"} or not parsed.hostname
                    or parsed.username or parsed.password or parsed.query or parsed.fragment):
                raise ConfigurationError("QDRANT_URL must be an HTTP(S) URL without embedded credentials.")
            if not self.qdrant_api_key:
                raise ConfigurationError("A Qdrant server requires QDRANT_API_KEY.")
            if parsed.scheme == "http" and parsed.hostname not in {"localhost", "127.0.0.1", "::1"}:
                # A private Kubernetes service can be explicitly trusted by its operator.
                if os.getenv("QDRANT_ALLOW_PRIVATE_HTTP") != "true":
                    raise ConfigurationError("Use HTTPS for remote Qdrant, or explicitly authorize private HTTP.")

    @classmethod
    def from_env(cls) -> Settings:
        load_dotenv(ROOT / ".env", override=False)
        raw = os.getenv("RAG_SIMILARITY_THRESHOLD", "").strip()
        return cls(
            docs_dir=_path("RAG_DOCS_DIR", "docs"),
            local_path=_path("QDRANT_LOCAL_PATH", ".rag-data/qdrant"),
            qdrant_url=os.getenv("QDRANT_URL", "").strip(),
            qdrant_api_key=os.getenv("QDRANT_API_KEY", ""),
            collection=os.getenv("QDRANT_COLLECTION", "devops_docs_onnx_v1"),
            similarity_threshold=float(raw) if raw else None,
            batch_size=int(os.getenv("RAG_BATCH_SIZE", "32")),
        )
