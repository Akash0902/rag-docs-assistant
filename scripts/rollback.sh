#!/usr/bin/env bash
# Choose explicit recorded revisions to avoid undoing an unaffected component.
set -euo pipefail
: "${API_REVISION:?Select API revision}" "${CHAT_REVISION:?Select chat revision}"
for component in api chat; do
  revision=$API_REVISION
  if [[ $component == chat ]]; then revision=$CHAT_REVISION; fi
  [[ $revision =~ ^[1-9][0-9]*$ ]] || exit 2
  kubectl -n rag-docs rollout history "deployment/$component" --revision="$revision" >/dev/null
done
kubectl -n rag-docs rollout undo deployment/api --to-revision="$API_REVISION"
kubectl -n rag-docs rollout status deployment/api --timeout=15m
kubectl -n rag-docs rollout undo deployment/chat --to-revision="$CHAT_REVISION"
kubectl -n rag-docs rollout status deployment/chat --timeout=8m
bash "$(dirname "$0")/smoke-test.sh"
