#!/usr/bin/env bash
# Use with a cluster administrator context on the intended K3s host only.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted &&
   ( ${GITHUB_REF:-} == refs/heads/feature || ${GITHUB_REF:-} == refs/heads/ngrok-blue-green-deployment ) &&
   ${GITHUB_EVENT_NAME:-} == push && ${KUBECONFIG:-} == "${RUNNER_TEMP:?}"/verify.*/config ]]
cd "$(dirname "$0")/.."
kubectl -n rag-docs get service api >/dev/null
k=(kubectl -n monitoring)
if [[ -z $(kubectl get ns monitoring --ignore-not-found -o name) ]]; then
  kubectl create namespace monitoring
fi
if [[ -z $("${k[@]}" get secret rag-grafana-login --ignore-not-found -o name) ]]; then
  umask 077
  password=$(mktemp)
  trap 'rm -f "$password"' EXIT
  openssl rand -hex 32 | tr -d '\n' > "$password"
  "${k[@]}" create secret generic rag-grafana-login --from-file=password="$password"
fi
"${k[@]}" create configmap rag-dashboard --from-file=monitoring/grafana/dashboard.json --dry-run=client -o yaml |
  "${k[@]}" apply -f -
"${k[@]}" apply -f monitoring/preview/stack.yaml
hash=$(cat monitoring/preview/stack.yaml monitoring/grafana/dashboard.json | sha256sum | cut -d' ' -f1)
"${k[@]}" patch deployment rag-monitor --type=merge -p "{\"spec\":{\"template\":{\"metadata\":{\"annotations\":{\"rag-config\":\"$hash\"}}}}}"
"${k[@]}" rollout status deployment/rag-monitor --timeout=6m
