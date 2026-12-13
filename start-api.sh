#!/bin/sh
set -eu
# Reconcile stable IDs on each container start, including changed or deleted files.
python -m ingestion.ingest ingest
exec python -m uvicorn app.api:app --host 0.0.0.0 --port 8000
