#!/usr/bin/env bash
set -euo pipefail
[[ ${RUNNER_ENVIRONMENT:-} == github-hosted && ${GITHUB_ACTIONS:-} == true ]]
state="${RUNNER_TEMP:?}/preview.state"
case "$1" in
  start) exec bash scripts/verify.sh ;;
  hold)
    [[ -f $state ]] || exit 0
    mapfile -t data < "$state"
    end=$(jq -er '.deadline' "$RUNNER_TEMP/reports/links.json")
    python3 scripts/check-preview.py &
    probe=$!
    trap 'kill "$probe" 2>/dev/null || true' EXIT
    declare -A stopped=()
    while (( $(date +%s) < end )); do
      for pid in "${data[@]:1}"; do
        if [[ -z ${stopped[$pid]:-} ]] && ! kill -0 "$pid" 2>/dev/null; then
          stopped[$pid]=1
          echo '::warning::One preview process stopped early. Keeping remaining links active.'
        fi
      done
      sleep 5
    done
    wait "$probe" || echo '::warning::Preview diagnostics could not finish.'
    trap - EXIT
    if (( ${#stopped[@]} )); then exit 1; fi
    if jq -e '.chat_requested and (.chat == "")' "$RUNNER_TEMP/reports/links.json" >/dev/null; then
      echo '::error::Requested chat was unavailable. Monitoring window completed.'
      exit 1
    fi ;;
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
