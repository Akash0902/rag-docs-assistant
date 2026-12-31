#!/usr/bin/env bash
set -euo pipefail
umask 077
[[ ( ${GITHUB_REF:-} == refs/heads/feature || ${GITHUB_REF:-} == refs/heads/ngrok-blue-green-deployment ) && ${GITHUB_EVENT_NAME:-} == push &&
   ${RUNNER_ENVIRONMENT:-} == github-hosted && ${GITHUB_ACTIONS:-} == true ]] || exit 2
state="${RUNNER_TEMP:?}/preview.state"
out="$RUNNER_TEMP/reports"
mapfile -t ids < "$state"
work=${ids[0]}
[[ $work == "$RUNNER_TEMP"/verify.* && -d $work ]]
url=https://same-late-chill.ngrok-free.dev
challenge_one() {
  local code
  code=$(curl -s --max-time 7 -H 'ngrok-skip-browser-warning: 1' -D "$work/ngrok.headers" \
    -o /dev/null -w '%{http_code}' "$1") || return 1
  [[ $code == 401 ]] && grep -qi '^www-authenticate: Basic realm="RAG preview"' "$work/ngrok.headers"
}
challenge() {
  local route
  local routes=(/ /grafana/api/health /prometheus/api/v1/targets)
  if [[ -f "$work/bg.conf" ]]; then routes+=(/argocd/ /preview/); fi
  for route in "${routes[@]}"; do
    challenge_one "$1$route" || { echo "Password challenge pending on $route"; return 1; }
  done
}
case "$1" in
install)
  sudo install -d -m 0755 /etc/apt/keyrings
  repo=https://ngrok-agent.s3.amazonaws.com
  curl -fsSL --retry 3 --max-time 45 "$repo/ngrok.asc" | sudo tee /etc/apt/keyrings/ngrok.asc >/dev/null
  sudo chmod 644 /etc/apt/keyrings/ngrok.asc
  echo "deb [signed-by=/etc/apt/keyrings/ngrok.asc] $repo bookworm main" | sudo tee /etc/apt/sources.list.d/ngrok.list >/dev/null
  sudo apt-get update -qq -o Dir::Etc::sourcelist=sources.list.d/ngrok.list -o Dir::Etc::sourceparts=-
  sudo apt-get install -y -qq ngrok
  ngrok version ;;
start)
  : "${NGROK_AUTHTOKEN:?Set the NGROK_AUTHTOKEN repository secret}"
  challenge http://127.0.0.1:28501
  ngrok http http://127.0.0.1:28501 --url "$url" --inspect=false --log=stdout \
    </dev/null >"$work/ngrok.log" 2>&1 &
  pid=$!
  unset NGROK_AUTHTOKEN
  printf '%s\n' "$pid" >> "$state"
  for attempt in {1..18}; do
    kill -0 "$pid" 2>/dev/null || break
    if challenge "$url"; then
      kill -0 "$pid" 2>/dev/null || break
      if curl -fsS --max-time 3 http://127.0.0.1:4040/api/endpoints |
        jq -e --arg url "$url" 'any(.endpoints[]?; (.url | rtrimstr("/")) == $url and (.upstream.url | rtrimstr("/")) == "http://127.0.0.1:28501")' >/dev/null; then
        echo 'ngrok endpoint verified. Password challenge returned HTTP 401.' > "$out/tunnel.txt"
        jq -n --arg chat "$url" --argjson deadline "$(( $(date +%s) + 900 ))" \
          '{enabled:true,provider:"ngrok",chat_auth:"password",chat_requested:true,$chat,$deadline}' > "$out/links.json"
        exit 0
      fi
    fi
    sleep 3
  done
  kill "$pid" 2>/dev/null || true
  reason=$(grep -Eo 'ERR_NGROK_[0-9]+' "$work/ngrok.log" | sort -u | head -3 || true)
  echo "ngrok endpoint or password challenge unverified. ${reason:-Check agent status and domain.}" | tee "$out/tunnel.txt"
  echo '::warning::Preview withheld. The hold step will fail after saving reports.' ;;
hold)
  deadline=$(jq -er '.deadline' "$out/links.json")
  while (( $(date +%s) < deadline )); do
    for pid in "${ids[@]:1}"; do kill -0 "$pid"; done
    challenge "$url" || { sleep 3; challenge "$url" || { echo '::error::Lost chat protection or connectivity.'; exit 1; }; }
    if [[ -f "$work/bg.conf" ]]; then
      active=$(curl -fsS --max-time 5 http://127.0.0.1:18080/release.txt)
      [[ $active == blue || $active == green ]]
      if [[ $active != "${previous_color:-}" ]]; then
        echo "Active Nova frontend at $(date -u +%FT%TZ) is $active" | tee -a "$GITHUB_STEP_SUMMARY"
        previous_color=$active
      fi
    fi
    sleep 30
  done ;;
*) exit 2 ;;
esac
