#!/usr/bin/env bash
# Temporary cluster on a fresh GitHub-hosted runner only.
set -Eeuo pipefail
cd "$(dirname "$0")/.."
if [[ ${GITHUB_ACTIONS:-} != true || ${RUNNER_ENVIRONMENT:-} != github-hosted ]]; then
  echo 'This script requires a GitHub-hosted Actions runner.' >&2
  exit 2
fi
: "${RUNNER_TEMP:?}" "${GH_TOKEN:?}" "${API_IMAGE:?}" "${CHAT_IMAGE:?}"
: "${GITHUB_RUN_ID:?}" "${GITHUB_RUN_ATTEMPT:?}" "${GITHUB_ACTOR:?}" "${GITHUB_STEP_SUMMARY:?}"
umask 077
[[ ( ${GITHUB_REF:-} == refs/heads/feature || ${GITHUB_REF:-} == refs/heads/ngrok-blue-green-deployment ) && ${GITHUB_EVENT_NAME:-} == push ]] || {
  echo "::error::This test runs only on feature or ngrok-blue-green-deployment pushes."
  exit 1
}
: "${PREVIEW_WEB_PASSWORD:?}" "${PREVIEW_CHAT_KEY:?}" "${PREVIEW_GROQ_KEY:?}"
image_key=${OPENAI_API_KEY:-}
unset OPENAI_API_KEY
bg=${ENABLE_BLUE_GREEN:-false}
operator_pw=${ARGO_OPERATOR_PASSWORD:-}
unset ARGO_OPERATOR_PASSWORD
web_password=${PREVIEW_WEB_PASSWORD:-}
unset PREVIEW_WEB_PASSWORD
chat_auth=disabled
if [[ -n $web_password ]]; then
  [[ $web_password =~ ^[0-9a-f]{64}$ && $web_password != "${PREVIEW_CHAT_KEY:-}" ]] || {
    echo '::error::Generate a distinct 64-character lowercase hex PREVIEW_WEB_PASSWORD.'
    exit 1
  }
fi
work=$(mktemp -d "$RUNNER_TEMP/verify.XXXXXX")
export KUBECONFIG="$work/config"
export DOCKER_CONFIG="$work/docker"
node="rag-verify-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
stage=initialization
created=false
connected=false
forward=''
tunnels=()
cleanup() {
  local rc=$?
  trap - EXIT ERR
  if (( rc == 0 )) && [[ -f "$RUNNER_TEMP/preview.state" ]]; then exit 0; fi
  set +e
  if (( rc != 0 )); then
    echo "K3s verification failed during $stage (exit $rc)." >> "$GITHUB_STEP_SUMMARY"
    if $created; then
      docker inspect --format 'K3s state={{.State.Status}} exit={{.State.ExitCode}} OOM={{.State.OOMKilled}}' "$node"
    fi
    if $connected; then
      kubectl --request-timeout=5s get pods -A
      kubectl --request-timeout=5s get events -A --sort-by=.lastTimestamp \
        -o custom-columns='NS:.metadata.namespace,OBJECT:.involvedObject.name,REASON:.reason' | tail -40
    fi
    if [[ -f "$work/forward.log" ]]; then tail -10 "$work/forward.log"; fi
  fi
  for pid in "${tunnels[@]}"; do kill "$pid" 2>/dev/null || true; done
  if [[ -n $forward ]]; then kill "$forward" 2>/dev/null || true; fi
  if $created; then docker rm -fv "$node" >/dev/null; fi
  rm -rf -- "$work"
  exit "$rc"
}
trap cleanup EXIT
trap 'rc=$?; echo "::error file=scripts/verify.sh,line=$LINENO::$stage failed (exit $rc)" >&2; exit "$rc"' ERR
step() {
  stage=$1
  echo "==> $stage"
}
retry() {
  local deadline=$((SECONDS + $1))
  shift
  until "$@"; do
    if (( SECONDS >= deadline )); then
      echo "Timed out during $stage" >&2
      return 1
    fi
    sleep 3
  done
}
node_registered() {
  docker exec "$node" cat /etc/rancher/k3s/k3s.yaml > "$work/raw" 2>/dev/null || return 1
  sed -E 's|^([[:space:]]*server:).*|\1 https://127.0.0.1:16443|' "$work/raw" > "$KUBECONFIG" || return 1
  grep -Eq '^[[:space:]]*server: https://127\.0\.0\.1:16443$' "$KUBECONFIG" || return 1
  kubectl --request-timeout=5s get nodes -o name 2>/dev/null | grep '^node/'
}
exists() {
  kubectl --request-timeout=5s get "$@" --ignore-not-found -o name | grep .
}
step 'Starting K3s'
extra_ports=()
if [[ $bg == true ]]; then
  [[ $operator_pw =~ ^[a-zA-Z0-9_-]{24,64}$ && $operator_pw != "$web_password" && $operator_pw != "$PREVIEW_CHAT_KEY" ]] || {
    echo '::error::Set an independent ARGO_OPERATOR_PASSWORD (24-64 ASCII letters, digits, underscores or hyphens).'
    exit 1
  }
  extra_ports=(-p 127.0.0.1:18080:30080 -p 127.0.0.1:18081:30081)
  printf '%s' "$GH_TOKEN" > "$work/git-token"
fi
mkdir "$DOCKER_CONFIG"
docker run -d --privileged --name "$node" -p 127.0.0.1:16443:6443 "${extra_ports[@]}" \
  rancher/k3s:v1.35.5-k3s1 server --disable=traefik --disable=servicelb --disable=metrics-server --secrets-encryption
created=true
step 'Waiting for node registration'
retry 270 node_registered
connected=true
step 'Waiting for node readiness'
kubectl wait --for=condition=Ready nodes --all --timeout=3m
for addon in coredns local-path-provisioner; do
  step "Waiting for deployment/$addon"
  retry 180 exists "deployment/$addon" -n kube-system
  kubectl -n kube-system rollout status "deployment/$addon" --timeout=3m
done
step 'Waiting for local-path storage'
retry 180 exists storageclass/local-path
step 'Preparing rag-docs namespace'
kubectl apply -f k8s/namespace.yaml
kubectl label namespace rag-docs pod-security.kubernetes.io/enforce=baseline --overwrite
retry 90 exists serviceaccount/default -n rag-docs
step 'Creating temporary pull and application secrets'
jq -n '{auths:{"ghcr.io":{auth:((env.GITHUB_ACTOR + ":" + env.GH_TOKEN) | @base64)}}}' > "$DOCKER_CONFIG/config.json"
unset GH_TOKEN
kubectl -n rag-docs create secret generic ghcr --type=kubernetes.io/dockerconfigjson --from-file=.dockerconfigjson="$DOCKER_CONFIG/config.json"
rm -f "$DOCKER_CONFIG/config.json"
chat_live=true
  if [[ ! $PREVIEW_CHAT_KEY =~ ^[A-Za-z0-9_-]{32,128}$ || ! $PREVIEW_GROQ_KEY =~ ^[A-Za-z0-9_-]{20,256}$ ]]; then
    echo '::error::Check preview secret lengths and remove whitespace or unsupported characters.'
    exit 1
  fi
for key in APP_API_KEY QDRANT_READ_KEY QDRANT_WRITE_KEY CHAT_ACCESS_KEY GROQ_API_KEY; do
  value=$(openssl rand -hex 32)
  if $chat_live; then
    case "$key" in
      CHAT_ACCESS_KEY) value=$PREVIEW_CHAT_KEY ;;
      GROQ_API_KEY) value=$PREVIEW_GROQ_KEY ;;
    esac
  fi
  printf '%s=%s\n' "$key" "$value"
done > "$work/keys"
unset value PREVIEW_CHAT_KEY PREVIEW_GROQ_KEY
kubectl -n rag-docs create secret generic rag-keys --from-env-file="$work/keys"
rm -f "$work/keys"
image_enabled=false
if [[ -n $image_key ]]; then
  image_enabled=true
  printf '%s' "$image_key" > "$work/image-key"
  unset image_key
  kubectl -n rag-docs create secret generic nova-image --from-file=OPENAI_API_KEY="$work/image-key"
  rm -f "$work/image-key"
fi
step 'Application deployment and smoke tests'
bash scripts/deploy.sh k3s
if $image_enabled; then
  kubectl -n rag-docs set env deployment/chat --from=secret/nova-image
  kubectl -n rag-docs rollout status deployment/chat --timeout=3m
fi
step 'Monitoring deployment'
bash scripts/monitor-preview.sh
step 'Grafana health and port forwarding'
kubectl -n monitoring port-forward --address 127.0.0.1 deployment/rag-monitor 19090:9090 13000:3000 >"$work/forward.log" 2>&1 &
forward=$!
grafana_ready() {
  curl -fsS --max-time 5 http://127.0.0.1:13000/api/health | jq -e '.database == "ok"' >/dev/null
}
retry 90 grafana_ready
step 'Grafana dashboard provisioning'
pass=$(kubectl -n monitoring get secret rag-grafana-login -o jsonpath='{.data.password}' | base64 -d)
test -n "$pass"
printf 'user = "admin:%s"\n' "$pass" > "$work/grafana.conf"
unset pass
dashboard_ready() {
  curl -fsS --max-time 5 --config "$work/grafana.conf" http://127.0.0.1:13000/api/dashboards/uid/rag-docs |
    jq -e '.dashboard.panels | type == "array" and length >= 6' >/dev/null
}
retry 90 dashboard_ready
step 'Prometheus API scrape'
scrape_ready() {
  curl -fsSG --max-time 5 --data-urlencode 'query=up{job="rag-api"}' http://127.0.0.1:19090/api/v1/query |
    jq -e '.status == "success" and any(.data.result[]; .value[1] == "1")' >/dev/null
}
retry 120 scrape_ready
echo 'K3s deployment, smoke tests, dashboard and API scrape passed.' >> "$GITHUB_STEP_SUMMARY"

step 'Export monitoring reports'
out="$RUNNER_TEMP/reports"
mkdir -p "$out"
kubectl get pods,deployments,services,pvc -A > "$out/kubernetes.txt"
curl -fsS --max-time 10 --config "$work/grafana.conf" http://127.0.0.1:13000/api/dashboards/uid/rag-docs |
  jq -e '.dashboard' > "$out/grafana-dashboard.json"
curl -fsSG --max-time 10 --data-urlencode 'query=up{job="rag-api"}' http://127.0.0.1:19090/api/v1/query |
  jq -e '.data.result | map({job:.metric.job,time:.value[0],up:.value[1]})' > "$out/prometheus.json"
curl -fsSG --max-time 10 --data-urlencode 'query=sum by (status) (rag_requests_total)' http://127.0.0.1:19090/api/v1/query |
  jq -e '.data.result | map({status:.metric.status,requests:.value[1]})' > "$out/requests.json"
jq -n '{enabled:false}' > "$out/links.json"
step 'Check Grafana viewer access to Prometheus'
# Exercise Grafana's panel query path without admin credentials.
payload=$(jq -nc '{from:"now-15m",to:"now",queries:[{refId:"A",datasource:{type:"prometheus",uid:"rag-prom"},expr:"up{job=\"rag-api\"}",instant:true,range:false,intervalMs:30000,maxDataPoints:300}]}')
code=$(curl -sS --max-time 15 -o "$work/viewer.json" -w '%{http_code}' \
  -H 'Content-Type: application/json' --data "$payload" http://127.0.0.1:13000/api/ds/query || true)
if [[ $code == 200 ]] && jq -e '.results.A | (.error == null and any(.frames[]?.data.values[1][]?; . == 1))' "$work/viewer.json" >/dev/null; then
  echo 'PASS - Grafana viewer query returned rag-api up through the local port. Browser and public authentication were not tested.' > "$out/grafana-check.txt"
else
  echo "FAIL - Grafana viewer query HTTP $code. Check the rag-prom data source and viewer permissions." > "$out/grafana-check.txt"
  echo "::error::$(cat "$out/grafana-check.txt")"
  exit 1
fi
if $chat_live; then
  step 'Forward and check NOVA'
  kubectl -n rag-docs port-forward --address 127.0.0.1 service/chat 18501:8501 \
    </dev/null >"$work/chat-forward.log" 2>&1 &
  tunnels+=("$!")
  retry 60 curl -fsS --max-time 4 -o /dev/null http://127.0.0.1:18501/_stcore/health
  if [[ -n $web_password ]]; then
    router_config="$PWD/nginx/nginx.conf"
    if [[ $bg == true ]]; then source platform/start.sh; fi
    step 'Validate Nginx and start the private preview router'
    /usr/sbin/nginx -t -p "$work/" -c "$router_config" -e stderr
    /usr/sbin/nginx -p "$work/" -c "$router_config" -e stderr -g 'daemon off;' </dev/null >"$work/router.log" 2>&1 &
    router=$!
    tunnels+=("$router")
    retry 20 curl -fsS --max-time 4 -o /dev/null http://127.0.0.1:28502/_stcore/health
    kill -0 "$router"
    step 'Check private chat gateway and NOVA web assets'
    PREVIEW_WEB_PASSWORD="$web_password" node scripts/chat-gateway.cjs </dev/null >"$work/gateway.log" 2>&1 &
    gateway=$!
    tunnels+=("$gateway")
    printf 'user = "preview:%s"\n' "$web_password" > "$work/web.conf"
    gateway_ready() {
      kill -0 "$gateway" && [[ $(curl -s --max-time 3 -o /dev/null -w '%{http_code}' http://127.0.0.1:28501/) == 401 ]]
    }
    retry 15 gateway_ready
    if [[ $bg == true ]]; then source platform/check.sh; fi
    curl -fsS --config "$work/web.conf" --max-time 10 http://127.0.0.1:28501/ > "$work/asset"
    grep -q 'id="root"' "$work/asset"
    js=$(grep -Eo '/assets/[A-Za-z0-9_-]+[.]js' "$work/asset" | head -1)
    [[ -n $js ]]
    curl -fsS --config "$work/web.conf" --max-time 10 -o /dev/null "http://127.0.0.1:28501$js"
    curl -fsS --config "$work/web.conf" --max-time 10 http://127.0.0.1:28501/nova/me | jq -e '.user == null' >/dev/null
    step 'Check Grafana and Prometheus through the protected proxy'
    via() { curl --config "$work/web.conf" -fsS --max-time 10 "http://127.0.0.1:28501/$1"; }
    via grafana/api/health | jq -e '.database=="ok"' >/dev/null
    via grafana/api/dashboards/uid/rag-docs | jq -e '.dashboard.uid=="rag-docs"' >/dev/null
    via prometheus/api/v1/targets | jq -e 'any(.data.activeTargets[]; .labels.job=="rag-api" and .health=="up")' >/dev/null
    via grafana/d/rag-docs/nova-ai > "$work/page"
    grep -q '/grafana/' "$work/page"
    via prometheus/targets > "$work/page"
    grep -qi '<html' "$work/page"
    rm -f "$work/web.conf" "$work/asset"
    chat_auth=password
  fi
fi
unset web_password
step 'Check password challenge before starting the chat tunnel'
[[ $chat_auth == password ]]
kill -0 "$gateway"
curl -sS --max-time 6 -D "$work/challenge" -o /dev/null http://127.0.0.1:28501/
grep -Eq '^HTTP/[^ ]+ 401' "$work/challenge"
grep -qi '^www-authenticate: Basic realm="RAG preview"' "$work/challenge"
printf '%s\n' "$work" "$forward" "${tunnels[@]}" > "$RUNNER_TEMP/preview.state"
