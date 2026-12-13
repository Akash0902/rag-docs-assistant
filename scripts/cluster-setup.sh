#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-minikube}" in
  eks) kubectl apply -f k8s/storage-eks.yaml ;;
  minikube) ;;
  *) exit 2 ;;
esac
kubectl apply -f k8s/namespace.yaml
kubectl apply -f k8s/security/rbac.yaml
if kubectl -n rag-docs get secret rag-keys -o name --ignore-not-found | grep -q rag-keys; then
  echo "Existing cluster keys preserved."
  exit 0
fi
umask 077
keys=$(mktemp)
trap 'rm -f "$keys"' EXIT
read -rsp 'Groq key: ' groq
echo
[[ -n "$groq" ]] || exit 2
{
  printf 'GROQ_API_KEY=%s\n' "$groq"
  for name in APP_API_KEY QDRANT_READ_KEY QDRANT_WRITE_KEY CHAT_ACCESS_KEY; do
    printf '%s=%s\n' "$name" "$(openssl rand -hex 32)"
  done
} > "$keys"
kubectl -n rag-docs create secret generic rag-keys --from-env-file="$keys"
