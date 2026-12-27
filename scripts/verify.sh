#!/usr/bin/env bash
# Temporary cluster on a fresh GitHub-hosted runner only.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted ]]
: "${RUNNER_TEMP:?}" "${GH_TOKEN:?}" "${API_IMAGE:?}" "${CHAT_IMAGE:?}"
umask 077
work=$(mktemp -d "$RUNNER_TEMP/verify.XXXXXX")
export KUBECONFIG="$work/config"
export DOCKER_CONFIG="$work/docker"
mkdir "$DOCKER_CONFIG"
node="rag-verify-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
cleanup() {
  rc=$?
  trap - EXIT
  set +e
  if (( rc != 0 )); then
    kubectl --request-timeout=5s get pods -A
    kubectl --request-timeout=5s get events -A --sort-by=.lastTimestamp | tail -40
  fi
  if [[ -n ${forward:-} ]]; then kill "$forward" 2>/dev/null || true; fi
  docker rm -fv "$node" >/dev/null
  rm -rf "$work"
  exit "$rc"
}
trap cleanup EXIT
docker run -d --privileged --name "$node" -p 127.0.0.1:16443:6443 \
  rancher/k3s:v1.35.5-k3s1 server --disable=traefik --disable=servicelb --disable=metrics-server --secrets-encryption
for i in {1..90}; do
  if docker exec "$node" cat /etc/rancher/k3s/k3s.yaml > "$work/raw" 2>/dev/null; then
    sed 's|127.0.0.1:6443|127.0.0.1:16443|' "$work/raw" > "$KUBECONFIG"
    if kubectl --request-timeout=4s get nodes -o name 2>/dev/null | grep -q '^node/'; then break; fi
  fi
  sleep 3
done
grep -q '127.0.0.1:16443' "$KUBECONFIG"
kubectl wait --for=condition=Ready nodes --all --timeout=3m
kubectl apply -f k8s/namespace.yaml
kubectl label namespace rag-docs pod-security.kubernetes.io/enforce=baseline
kubectl -n kube-system rollout status deployment/coredns --timeout=3m
kubectl -n kube-system rollout status deployment/local-path-provisioner --timeout=3m
printf '%s' "$GH_TOKEN" | docker login ghcr.io --username "$GITHUB_ACTOR" --password-stdin
unset GH_TOKEN
kubectl -n rag-docs create secret generic ghcr --type=kubernetes.io/dockerconfigjson --from-file=.dockerconfigjson="$DOCKER_CONFIG/config.json"
for key in APP_API_KEY QDRANT_READ_KEY QDRANT_WRITE_KEY CHAT_ACCESS_KEY GROQ_API_KEY; do
  printf '%s=%s\n' "$key" "$(openssl rand -hex 32)"
done > "$work/keys"
kubectl -n rag-docs create secret generic rag-keys --from-env-file="$work/keys"
bash scripts/deploy.sh k3s
bash scripts/monitor.sh
kubectl -n monitoring port-forward deployment/rag-monitor 19090:9090 13000:3000 >"$work/forward.log" 2>&1 &
forward=$!
curl -fsS --retry 8 --retry-all-errors --retry-delay 2 http://127.0.0.1:13000/api/health | jq -e '.database == "ok"'
pass=$(kubectl -n monitoring get secret rag-grafana-login -o jsonpath='{.data.password}' | base64 -d)
curl -fsS -u "admin:$pass" http://127.0.0.1:13000/api/dashboards/uid/rag-docs | jq -e '.dashboard.panels | length >= 6'
for i in {1..24}; do
  if curl -fsSG --data-urlencode 'query=up{job="rag-api"}' http://127.0.0.1:19090/api/v1/query |
    jq -e '.data.result[0].value[1]=="1"' >/dev/null; then
    echo 'K3s ingestion, auth, refusal, chat, Qdrant, dashboard and API scrape passed.' >> "$GITHUB_STEP_SUMMARY"
    exit 0
  fi
  sleep 5
done
echo "::error::Prometheus could not scrape the API"
exit 1
