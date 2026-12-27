#!/usr/bin/env bash
# The cluster administrator creates the namespace and credentials before the first deploy.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${API_IMAGE:?Set API_IMAGE}" "${CHAT_IMAGE:?Set CHAT_IMAGE}"
target=${1:-minikube}
case "$target" in
  eks|minikube|k3s) ;;
  *) echo 'Use eks, k3s or minikube.' >&2; exit 2 ;;
esac
for image in "$API_IMAGE" "$CHAT_IMAGE"; do
  [[ $image =~ ^[a-zA-Z0-9._/@:-]+$ ]] || exit 2
  if [[ $target != minikube && ! $image =~ ^ghcr.io/[a-z0-9._/-]+@sha256:[0-9a-f]{64}$ ]]; then
    echo "K3s and EKS require image digests." >&2
    exit 2
  fi
done
k=(kubectl -n rag-docs)
"${k[@]}" get secret rag-keys -o name
"${k[@]}" apply -f k8s/security/service-account.yaml -f k8s/security/network-policy.yaml -f k8s/configmap.yaml
if "${k[@]}" get secret ghcr --ignore-not-found -o name | grep -q ghcr; then
  "${k[@]}" patch serviceaccount rag-runtime --type merge -p '{"imagePullSecrets":[{"name":"ghcr"}]}'
fi
if [[ $target == eks ]]; then
  sed '/^spec:$/a\  storageClassName: rag-gp3' k8s/qdrant/pvc.yaml | "${k[@]}" apply -f -
else
  "${k[@]}" apply -f k8s/qdrant/pvc.yaml
fi
"${k[@]}" apply -f k8s/qdrant/service.yaml -f k8s/qdrant/statefulset.yaml
"${k[@]}" rollout status statefulset/qdrant --timeout=8m
# Separate each release's index so a failed ingestion cannot change the live collection.
release=$(printf '%s' "$API_IMAGE" | sha256sum | cut -c1-16)
collection="docs_$release"
render() {
  sed -e "s/release-collection/$collection/" -e "s|image: api-image$|image: $API_IMAGE|" -e "s|image: chat-image$|image: $CHAT_IMAGE|" "$1"
}
"${k[@]}" delete job ingest --ignore-not-found --wait
render k8s/ingestion/job.yaml | "${k[@]}" apply -f -
if ! "${k[@]}" wait --for=condition=complete job/ingest --timeout=21m; then
  "${k[@]}" logs job/ingest --tail=40
  exit 1
fi
"${k[@]}" apply -f k8s/backend/service.yaml -f k8s/frontend/service.yaml
render k8s/backend/deployment.yaml | "${k[@]}" apply -f -
"${k[@]}" rollout status deployment/api --timeout=15m
render k8s/frontend/deployment.yaml | "${k[@]}" apply -f -
"${k[@]}" rollout status deployment/chat --timeout=8m
bash scripts/smoke-test.sh
