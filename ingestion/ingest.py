"""Preflight, index, retrieve and evaluate documents without calling an LLM."""

from __future__ import annotations

import argparse
import hashlib
import importlib.metadata
import json
import math
import sys
import uuid
from dataclasses import dataclass
from pathlib import Path

from app.config import (
    CHUNK_OVERLAP,
    CHUNK_SIZE,
    MODEL_LIMIT,
    MODEL_NAME,
    MODEL_REVISION,
    TOP_K,
    VECTOR_SIZE,
    ConfigurationError,
    Settings,
)

MAX_FILE_BYTES = 1_000_000
MAX_DOCUMENTS = 100
MAX_CHUNKS = 5_000
INDEX_SIGNATURE = f"{MODEL_NAME}@{MODEL_REVISION}:{CHUNK_SIZE}:{CHUNK_OVERLAP}:cosine:onnx-v1"
NAMESPACE = uuid.UUID("8486d64d-2903-4b85-8bb2-26a8a9154fee")


class InputError(ValueError):
    """Safe input validation message."""


class IndexErrorSafe(RuntimeError):
    """Safe indexing or embedding validation message."""


@dataclass(frozen=True)
class Chunk:
    source: str
    document_id: str
    chunk_id: str
    text: str
    position: int
    token_count: int

    @property
    def payload(self) -> dict:
        return {
            "source": self.source,
            "document_id": self.document_id,
            "chunk_id": self.chunk_id,
            "position": self.position,
            "text": self.text,
            "token_count": self.token_count,
            "content_sha256": hashlib.sha256(self.text.encode("utf-8")).hexdigest(),
            "index_signature": INDEX_SIGNATURE,
        }


def document_files(directory: Path) -> list[Path]:
    """Do not traverse symlinks or read files outside the approved docs directory."""
    if not directory.is_dir():
        raise InputError("Documentation directory does not exist.")
    files = sorted(p for p in directory.rglob("*") if p.suffix.lower() in {".md", ".txt"})
    if len(files) > MAX_DOCUMENTS:
        raise InputError(f"Corpus exceeds the {MAX_DOCUMENTS}-file limit.")
    approved = []
    root = directory.resolve()
    for path in files:
        if path.is_symlink() or not path.resolve().is_relative_to(root):
            raise InputError("Symlink or out-of-directory document rejected.")
        if not path.is_file():
            continue
        if path.stat().st_size > MAX_FILE_BYTES:
            raise InputError("Document exceeds the maximum supported size.")
        approved.append(path)
    if not approved:
        raise InputError("No Markdown or TXT documents found; existing index was not modified.")
    return approved


def stable_ids(source: str, position: int) -> tuple[str, str]:
    doc = uuid.uuid5(NAMESPACE, source)
    return str(doc), str(uuid.uuid5(doc, str(position)))


def load_model():
    from ingestion.onnx_encoder import MiniLMEncoder

    return MiniLMEncoder()


def token_count(tokenizer, text: str, *, special_tokens: bool = False) -> int:
    return len(tokenizer.encode(text, add_special_tokens=special_tokens).ids)


def validate_text(model, text: str, *, chunk: bool = False) -> None:
    if not text.strip():
        raise InputError("Empty text cannot be embedded.")
    limit = min(MODEL_LIMIT, model.max_seq_length)
    if token_count(model.tokenizer, text, special_tokens=True) > limit:
        raise InputError(f"Text exceeds the {limit}-token embedding limit; no silent truncation.")
    if chunk and token_count(model.tokenizer, text) > CHUNK_SIZE:
        raise InputError("Chunk exceeds the configured 200-token budget.")


def split_document(text, tokenizer):
    """Pack paragraphs into token-limited excerpts, retaining original source text."""
    from collections import deque

    def units(value, separators):
        size = token_count(tokenizer, value)
        if size < CHUNK_SIZE or not separators:
            yield value, size
            return
        sep, *rest = separators
        if not sep:
            for char in value:
                yield char, token_count(tokenizer, char)
            return
        for index, part in enumerate(value.split(sep)):
            segment = (sep if index else "") + part
            if segment:
                yield from units(segment, rest)

    window = deque()
    total = 0
    for part, size in units(text, ("\n\n", "\n", " ", "")):
        if total + size > CHUNK_SIZE:
            excerpt = "".join(item for item, _ in window).strip()
            if excerpt:
                yield excerpt
            while window and (total > CHUNK_OVERLAP or total + size > CHUNK_SIZE):
                total -= window.popleft()[1]
        window.append((part, size))
        total += size
    excerpt = "".join(item for item, _ in window).strip()
    if excerpt:
        yield excerpt


def make_chunks(directory: Path, model) -> list[Chunk]:
    result = []
    for path in document_files(directory):
        source = path.relative_to(directory).as_posix()
        content = path.read_text(encoding="utf-8-sig")
        for position, text in enumerate(split_document(content, model.tokenizer)):
            validate_text(model, text, chunk=True)
            document_id, chunk_id = stable_ids(source, position)
            result.append(Chunk(source, document_id, chunk_id, text, position,
                                token_count(model.tokenizer, text)))
            if len(result) > MAX_CHUNKS:
                raise InputError("Corpus exceeds the chunk limit.")
    if not result:
        raise InputError("Corpus has no nonempty chunks; existing index was not modified.")
    return result


def encode(model, texts: list[str], batch_size: int) -> list[list[float]]:
    vectors = model.encode(texts, batch_size=batch_size).tolist()
    if len(vectors) != len(texts):
        raise IndexErrorSafe("Unexpected embedding count.")
    for vector in vectors:
        if len(vector) != VECTOR_SIZE or not all(math.isfinite(x) for x in vector):
            raise IndexErrorSafe("Invalid embedding vector.")
        if not math.isclose(math.sqrt(sum(x*x for x in vector)), 1, rel_tol=1e-3):
            raise IndexErrorSafe("Unexpected unnormalized or zero vector.")
    return vectors


def open_client(settings: Settings):
    from qdrant_client import QdrantClient

    if settings.qdrant_url:
        return QdrantClient(url=settings.qdrant_url, api_key=settings.qdrant_api_key, timeout=30)
    settings.local_path.mkdir(parents=True, exist_ok=True)
    return QdrantClient(path=str(settings.local_path))


def check_collection(client, settings: Settings, *, create: bool = False) -> None:
    from qdrant_client import models

    if not client.collection_exists(settings.collection):
        if not create:
            raise IndexErrorSafe("Index not found; run ingest first.")
        client.create_collection(
            collection_name=settings.collection,
            vectors_config=models.VectorParams(size=VECTOR_SIZE, distance=models.Distance.COSINE),
        )
    params = client.get_collection(settings.collection).config.params.vectors
    if (not isinstance(params, models.VectorParams) or params.size != VECTOR_SIZE
            or params.distance != models.Distance.COSINE):
        raise IndexErrorSafe("Incompatible collection; choose a new collection, do not overwrite it.")


def existing_ids(client, settings: Settings) -> set[str]:
    ids = set()
    offset = None
    while True:
        records, offset = client.scroll(
            collection_name=settings.collection, limit=128, offset=offset,
            with_payload=["index_signature"], with_vectors=False,
        )
        for record in records:
            if (record.payload or {}).get("index_signature") != INDEX_SIGNATURE:
                raise IndexErrorSafe("Collection contains incompatible or foreign data; no writes performed.")
            ids.add(str(record.id))
        if offset is None:
            return ids


def index_documents(client, settings: Settings, model) -> dict:
    from qdrant_client import models

    # Validate the entire corpus and compute all embeddings before any index updates.
    chunks = make_chunks(settings.docs_dir, model)
    vectors = encode(model, [c.text for c in chunks], settings.batch_size)
    check_collection(client, settings, create=True)
    old = existing_ids(client, settings)
    new = {chunk.chunk_id for chunk in chunks}
    if len(new) != len(chunks):
        raise IndexErrorSafe("Duplicate chunk IDs detected.")
    for start in range(0, len(chunks), settings.batch_size):
        points = [
            models.PointStruct(id=c.chunk_id, vector=v, payload=c.payload)
            for c, v in zip(chunks[start:start+settings.batch_size],
                            vectors[start:start+settings.batch_size], strict=True)
        ]
        client.upsert(collection_name=settings.collection, points=points, wait=True)
    stale = sorted(old - new)
    for start in range(0, len(stale), 128):
        client.delete(collection_name=settings.collection,
                      points_selector=models.PointIdsList(points=stale[start:start+128]), wait=True)
    actual = existing_ids(client, settings)
    if actual != new:
        raise IndexErrorSafe("Index reconciliation failed; do not serve queries.")
    return {"documents": len({c.document_id for c in chunks}), "chunks": len(new),
            "new": len(new-old), "existing": len(old & new), "removed": len(stale),
            "dimensions": VECTOR_SIZE, "collection": settings.collection}


def retrieve(client, settings: Settings, model, question: str) -> list[dict]:
    from qdrant_client import models

    validate_text(model, question)
    check_collection(client, settings)
    result = client.query_points(
        collection_name=settings.collection,
        query=encode(model, [question], 1)[0],
        query_filter=models.Filter(must=[models.FieldCondition(
            key="index_signature", match=models.MatchValue(value=INDEX_SIGNATURE))]),
        limit=TOP_K, with_payload=True, with_vectors=False,
    )
    hits = []
    for point in result.points:
        payload = point.payload or {}
        hits.append({"source": payload["source"], "document_id": payload["document_id"],
                     "chunk_id": payload["chunk_id"], "text": payload["text"],
                     "score": float(point.score)})
    return hits


# A small labeled evaluation for the supplied approved corpus, not a production benchmark.
EVAL_CASES = [
    ("How do I inspect the logs of a running Docker container?", "docker.md"),
    ("What is the difference between a Docker image and a container?", "docker.md"),
    ("How does a Kubernetes Deployment perform a rolling update?", "kubernetes.md"),
    ("What is the purpose of a ClusterIP Service?", "kubernetes.md"),
    ("How do I check disk usage and available filesystem space on Linux?", "linux.md"),
    ("How do I inspect a failed systemd service?", "linux.md"),
    ("How can GitHub Actions authenticate to AWS without permanent credentials?", "github-actions.md"),
    ("How can I avoid publishing images from untrusted pull requests?", "github-actions.md"),
    ("Why is a Kubernetes pod in CrashLoopBackOff and where are previous logs?", "troubleshooting.md"),
    ("How do I diagnose ImagePullBackOff?", "troubleshooting.md"),
    ("How do I bake a chocolate cake?", None),
    ("What are the symptoms of measles?", None),
    ("Who won the 1986 football World Cup?", None),
    ("How do I change my passport address?", None),
    ("What is the orbital period of Neptune?", None),
]


def calibrate(rows: list[dict]) -> dict:
    positives = [r for r in rows if r["expected_source"] is not None]
    negatives = [r for r in rows if r["expected_source"] is None]
    if not positives or not negatives:
        raise InputError("Calibration requires both answerable and unsupported examples.")
    hits = sum(r["relevant_score"] is not None for r in positives)
    recall = hits / len(positives)
    if recall != 1:
        return {"status": "not_calibrated", "recall_at_5": recall,
                "reason": "Not all expected sources retrieved.", "threshold": None}
    low_positive = min(r["relevant_score"] for r in positives)
    high_negative = max(r["top_score"] if r["top_score"] is not None else -1 for r in negatives)
    if high_negative >= low_positive:
        return {"status": "not_calibrated", "recall_at_5": recall,
                "reason": "Positive and negative scores overlap.", "threshold": None}
    return {"status": "calibrated", "recall_at_5": recall,
            "threshold": round((low_positive + high_negative) / 2, 6),
            "lowest_relevant_score": low_positive, "highest_negative_score": high_negative,
            "caution": "Initial corpus only; validate on independent and adversarial questions before production."}


def evaluate(client, settings: Settings, model) -> dict:
    rows = []
    for question, source in EVAL_CASES:
        hits = retrieve(client, settings, model, question)
        relevant = [h["score"] for h in hits if h["source"] == source]
        rows.append({"question": question, "expected_source": source,
                     "top_source": hits[0]["source"] if hits else None,
                     "top_score": hits[0]["score"] if hits else None,
                     "relevant_score": max(relevant) if relevant else None})
    return {"collection": settings.collection, "index_signature": INDEX_SIGNATURE,
            **calibrate(rows), "cases": rows}


def preflight(settings: Settings, model) -> dict:
    versions = {n: importlib.metadata.version(n) for n in (
        "onnxruntime", "tokenizers", "huggingface-hub", "numpy", "qdrant-client")}
    vector = encode(model, ["Check Kubernetes deployment health."], 1)[0]
    # A dedicated temporary in-memory probe, never writes to the configured collection.
    from qdrant_client import QdrantClient, models
    probe = QdrantClient(":memory:")
    try:
        probe.create_collection("probe", vectors_config=models.VectorParams(
            size=VECTOR_SIZE, distance=models.Distance.COSINE))
        probe.upsert("probe", [models.PointStruct(id=1, vector=vector)], wait=True)
        if probe.count("probe", exact=True).count != 1:
            raise IndexErrorSafe("Qdrant probe failed.")
    finally:
        probe.close()
    client = open_client(settings)
    try:
        client.get_collections()
    finally:
        client.close()
    return {"python": sys.version.split()[0], "dependencies": versions,
            "model_revision": MODEL_REVISION, "model_limit": model.max_seq_length,
            "dimensions": len(vector), "qdrant_connection": "ok",
            "mode": "server" if settings.qdrant_url else "embedded",
            "persistence": "verify after ingestion by reopening in a separate process"}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    for command in ("preflight", "ingest", "evaluate", "status"):
        commands.add_parser(command)
    search = commands.add_parser("search")
    search.add_argument("question")
    args = parser.parse_args(argv)
    try:
        settings = Settings.from_env()
        if args.command == "status":
            client = open_client(settings)
            try:
                check_collection(client, settings)
                report = {"collection": settings.collection,
                          "chunks": len(existing_ids(client, settings)), "dimensions": VECTOR_SIZE}
            finally:
                client.close()
        else:
            model = load_model()
            if args.command == "preflight":
                report = preflight(settings, model)
            else:
                client = open_client(settings)
                try:
                    if args.command == "ingest":
                        report = index_documents(client, settings, model)
                    elif args.command == "evaluate":
                        report = evaluate(client, settings, model)
                        destination = settings.local_path.parent / "retrieval-evaluation.json"
                        destination.parent.mkdir(parents=True, exist_ok=True)
                        destination.write_text(json.dumps(report, indent=2), encoding="utf-8")
                    else:
                        hits = retrieve(client, settings, model, args.question)
                        threshold = settings.similarity_threshold
                        report = {"mode": "retrieval only", "threshold": threshold,
                                  "eligible_hits": None if threshold is None else
                                  sum(h["score"] >= threshold for h in hits), "hits": hits}
                finally:
                    client.close()
        print(json.dumps(report, indent=2, ensure_ascii=True))
        return 2 if report.get("status") == "not_calibrated" else 0
    except Exception as exc:
        # No raw provider exceptions: they may contain URLs, request payloads or credentials.
        detail = str(exc) if isinstance(exc, (ConfigurationError, InputError, IndexErrorSafe)) else (
            "Check configuration, network, model access, dependencies and docs."
        )
        print(f"Ingestion command failed ({type(exc).__name__}): {detail} "
              "No generation attempted.", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
