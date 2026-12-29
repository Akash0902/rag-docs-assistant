#!/usr/bin/env bash
set -euo pipefail
[[ ${RUNNER_ENVIRONMENT:-} == github-hosted && ${GITHUB_ACTIONS:-} == true ]]
state="${RUNNER_TEMP:?}/preview.state"
case "$1" in
  start) exec bash scripts/verify.sh ;;
  hold)
    [[ -f $state ]] || exit 0
    mapfile -t data < "$state"
    report="$RUNNER_TEMP/reports"
    jq -e '.enabled == true' "$report/links.json" >/dev/null || {
      echo '::error::No verified chatbot link. See the DNS report.'
      exit 1
    }
    python3 scripts/public-dns.py hold "$state" "$report" ;;
  stop)
    if [[ -f $state ]]; then
      mapfile -t data < "$state"
      for pid in "${data[@]:1}"; do kill "$pid" 2>/dev/null || true; done
      [[ ${data[0]} == "$RUNNER_TEMP"/verify.* ]] && rm -rf -- "${data[0]}"
      rm -f "$state"
      docker rm -fv "rag-verify-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT" >/dev/null
      echo '### Live monitoring ended' >> "$GITHUB_STEP_SUMMARY"
    fi
    if [[ -n ${REPORT_URL:-} ]]; then
      echo "[Download monitoring reports]($REPORT_URL) · 7-day retention requested" >> "$GITHUB_STEP_SUMMARY"
    fi ;;
  *) exit 2 ;;
esac
