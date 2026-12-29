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
web_password=${PREVIEW_WEB_PASSWORD:-}
unset PREVIEW_WEB_PASSWORD
chat_auth=email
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
  for pid in "${workers[@]}"; do kill "$pid" 2>/dev/null || true; done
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
mkdir "$DOCKER_CONFIG"
docker run -d --privileged --name "$node" -p 127.0.0.1:16443:6443 \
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
chat_live=false
if [[ -n ${PREVIEW_EMAIL:-} && -n ${PREVIEW_CHAT_KEY:-} && -n ${PREVIEW_GROQ_KEY:-} ]]; then
  if [[ ! $PREVIEW_CHAT_KEY =~ ^[A-Za-z0-9_-]{32,128}$ || ! $PREVIEW_GROQ_KEY =~ ^[A-Za-z0-9_-]{20,256}$ ]]; then
    echo '::error::Check preview secret lengths and remove whitespace or unsupported characters.'
    exit 1
  fi
  chat_live=true
elif [[ -n ${PREVIEW_EMAIL:-} ]]; then
  echo '::warning::Monitoring only. Set PREVIEW_CHAT_KEY and PREVIEW_GROQ_KEY for chat.'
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
step 'Application deployment and smoke tests'
bash scripts/deploy.sh k3s
step 'Monitoring deployment'
# Only this disposable cluster gets OTP-fronted viewer access.
if [[ -n ${PREVIEW_EMAIL:-} ]]; then
  sed -i '/- name: GF_SECURITY_ADMIN_PASSWORD/i\            - {name: GF_AUTH_ANONYMOUS_ENABLED, value: "true"}\n            - {name: GF_AUTH_ANONYMOUS_ORG_ROLE, value: "Viewer"}' monitoring/k3s/stack.yaml
fi
bash scripts/monitor.sh
step 'Grafana health and port forwarding'
kubectl -n monitoring port-forward deployment/rag-monitor 19090:9090 13000:3000 >"$work/forward.log" 2>&1 &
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
if [[ -z ${PREVIEW_EMAIL:-} ]]; then
  echo '::warning::Set the PREVIEW_EMAIL repository secret for live dashboards. Reports only.'
  exit 0
fi
step 'Check Grafana viewer access to Prometheus'
# Exercise Grafana's panel query path without admin credentials.
payload=$(jq -nc '{from:"now-15m",to:"now",queries:[{refId:"A",datasource:{type:"prometheus",uid:"rag-prom"},expr:"up{job=\"rag-api\"}",instant:true,range:false,intervalMs:30000,maxDataPoints:300}]}')
code=$(curl -sS --max-time 15 -o "$work/viewer.json" -w '%{http_code}' \
  -H 'Content-Type: application/json' --data "$payload" http://127.0.0.1:13000/api/ds/query || true)
if [[ $code == 200 ]] && jq -e '.results.A | (.error == null and any(.frames[]?.data.values[1][]?; . == 1))' "$work/viewer.json" >/dev/null; then
  echo 'PASS - Grafana viewer query returned rag-api up through the local port. Browser and Cloudflare authentication were not tested.' > "$out/grafana-check.txt"
else
  echo "FAIL - Grafana viewer query HTTP $code. Check the rag-prom data source and viewer permissions." > "$out/grafana-check.txt"
  echo "::warning::$(cat "$out/grafana-check.txt")"
fi
ports=(13000 19090)
chat_url=''
if $chat_live; then
  step 'Forward and check Streamlit'
  kubectl -n rag-docs port-forward --address 127.0.0.1 service/chat 18501:8501 \
    </dev/null >"$work/chat-forward.log" 2>&1 &
  tunnels+=("$!")
  retry 60 curl -fsS --max-time 4 -o /dev/null http://127.0.0.1:18501/_stcore/health
  if [[ -n $web_password ]]; then
    step 'Check private chat gateway and Streamlit modules'
    PREVIEW_WEB_PASSWORD="$web_password" node scripts/chat-gateway.cjs </dev/null >"$work/gateway.log" 2>&1 &
    gateway=$!
    tunnels+=("$gateway")
    printf 'user = "preview:%s"\n' "$web_password" > "$work/web.conf"
    gateway_ready() {
      kill -0 "$gateway" && [[ $(curl -s --max-time 3 -o /dev/null -w '%{http_code}' http://127.0.0.1:28501/) == 401 ]]
    }
    retry 15 gateway_ready
    kubectl -n rag-docs exec deployment/chat -- python -c '
from pathlib import Path
import streamlit
root = Path(streamlit.__file__).parent / "static"
for widget in ("Button", "ChatInput"):
    matches = sorted(root.rglob(widget + ".*.js"))
    if not matches:
        raise RuntimeError("Missing Streamlit module: " + widget)
    print(matches[0].name)
' > "$work/widgets"
    [[ $(wc -l < "$work/widgets") == 2 ]]
    while read -r asset; do
      [[ $asset =~ ^(Button|ChatInput)\.[A-Za-z0-9_-]+\.js$ ]]
      mime=$(curl -fsS --config "$work/web.conf" --max-time 10 -o "$work/asset" -w '%{content_type}' "http://127.0.0.1:28501/static/js/$asset")
      [[ $mime == *javascript* && -s $work/asset ]]
      echo "Verified $asset through authenticated loopback gateway"
    done < "$work/widgets"
    rm -f "$work/web.conf" "$work/asset"
    chat_auth=password
  fi
  ports+=(18501)
fi
unset web_password
step 'Start protected Cloudflare preview'
bash scripts/cloudflare.sh install "$work"
# Each tunnel is owned by this shell. A failed endpoint never resets a healthy one.
declare -A workers=() streak=() names=([18501]=Chat [13000]=Grafana [19090]=Prometheus)
start_endpoint() {
  local p=$1 target=$1
  local -a options=(--allowed-mail "$PREVIEW_EMAIL")
  if [[ $p == 18501 && $chat_auth == password ]]; then
    kill -0 "$gateway"
    target=28501
    options=()
  fi
  : > "$work/$p.log"
  "$work/cloudflared" tunnel --url "http://127.0.0.1:$target" "${options[@]}" \
    </dev/null >"$work/$p.log" 2>&1 &
  workers[$p]=$!
  streak[$p]=0
  : > "$work/$p.url"
}
stop_endpoint() {
  local p=$1
  kill "${workers[$p]}" 2>/dev/null || true
  wait "${workers[$p]}" 2>/dev/null || true
  unset "workers[$p]"
}
tunnel_state() {
  local log="$work/$1.log" hint=none
  # Keep raw connector logs private. Only emit fixed diagnostic categories.
  if grep -Eqi '429|too many requests|rate limit' "$log"; then hint=rate-limit
  elif grep -Eqi 'failed to request quick tunnel|error requesting quick tunnel' "$log"; then hint=allocation-error
  elif grep -Eqi 'no such host|temporary failure in name resolution' "$log"; then hint=connector-dns
  elif grep -Eqi 'timeout|timed out' "$log"; then hint=timeout
  elif grep -Eqi 'unauthorized|forbidden' "$log"; then hint=authorization
  elif grep -Eqi 'flag provided but not defined|unknown flag' "$log"; then hint=unsupported-flag
  elif grep -Eqi ' ERR | FTL ' "$log"; then hint=connector-error
  fi
  echo "connector=$2 log-hint=$hint"
}
probe_endpoint() {
  local p=$1 url
  if ! kill -0 "${workers[$p]}" 2>/dev/null; then
    tunnel_state "$p" exited
    return 1
  fi
  if ! grep -qi 'Registered tunnel connection' "$work/$p.log"; then
    tunnel_state "$p" awaiting-registration
    return 1
  fi
  # Only use the assigned URL, never later URLs logged by the login redirect.
  url=$(grep -Eo 'https://[a-z0-9-]+[.]trycloudflare[.]com' "$work/$p.log" |
    grep -vE '^https://(login|api)[.]trycloudflare[.]com$' | sed -n '1p') || url=''
  if [[ -z $url ]]; then
    tunnel_state "$p" missing-url
    return 1
  fi
  printf '%s\n' "$url" > "$work/$p.url"
  python3 scripts/check-preview.py --ready < "$work/$p.url" || return 1
  if [[ $p == 18501 && $chat_auth == password ]]; then
    kill -0 "$gateway" || return 1
    curl -sS --max-time 6 -D "$work/challenge" -o /dev/null "$url/" || return 1
    grep -Eq '^HTTP/[^ ]+ 401' "$work/challenge" || return 1
    grep -qi '^www-authenticate: Basic realm="RAG preview"' "$work/challenge" || return 1
  fi
  return 0
}
if $chat_live; then ports=(18501 13000 19090); fi
declare -A checks=()
for p in "${ports[@]}"; do start_endpoint "$p"; done
for attempt in 1 2; do
  until_time=$((SECONDS + (attempt == 1 ? 60 : 180)))
  while (( SECONDS < until_time )); do
    for p in "${ports[@]}"; do
      (if probe_endpoint "$p"; then exit 0; else exit 1; fi) > "$work/$p.result" 2>&1 &
      checks[$p]=$!
    done
    complete=true
    for p in "${ports[@]}"; do
      if wait "${checks[$p]}"; then
        streak[$p]=$((streak[$p]+1))
      else
        streak[$p]=0
      fi
      echo "${names[$p]} port $p: $(cat "$work/$p.result") consecutive passes=${streak[$p]}"
      if (( streak[$p] < 2 )); then complete=false; fi
    done
    if $complete; then break 2; fi
    sleep 5
  done
  if (( attempt == 1 )); then
    for p in "${ports[@]}"; do
      if (( streak[$p] < 2 )); then
        if kill -0 "${workers[$p]}" 2>/dev/null &&
           grep -qi 'Registered tunnel connection' "$work/$p.log" &&
           [[ -s "$work/$p.url" ]]; then
          echo "Keeping registered ${names[$p]} tunnel while public checks continue."
          continue
        fi
        echo "::warning::Restarting ${names[$p]} connector once after startup failure."
        stop_endpoint "$p"
        start_endpoint "$p"
      fi
    done
  fi
done
unset PREVIEW_EMAIL
count=0
for p in "${ports[@]}"; do
  if (( streak[$p] >= 2 )) && kill -0 "${workers[$p]}" 2>/dev/null; then
    count=$((count+1))
  else
    echo "::warning::${names[$p]} unavailable after public checks. Link withheld."
    : > "$work/$p.url"
    stop_endpoint "$p"
  fi
done
if (( count == 0 )); then
  echo '::error::No preview passed public checks. See connector, DNS and HTTPS results above.'
  exit 1
fi
if $chat_live; then chat_url=$(cat "$work/18501.url"); fi
deadline=$(( $(date +%s) + 900 ))
jq -n --arg grafana "$(cat "$work/13000.url")" --arg prometheus "$(cat "$work/19090.url")" \
  --arg chat_auth "$chat_auth" --arg chat "$chat_url" --argjson chat_requested "$chat_live" \
  --argjson deadline "$deadline" '{enabled:true,$chat_auth,$chat_requested,$chat,$grafana,$prometheus,$deadline}' > "$out/links.json"
printf '%s\n' "$work" "$forward" "${tunnels[@]}" "${workers[@]}" > "$RUNNER_TEMP/preview.state"
