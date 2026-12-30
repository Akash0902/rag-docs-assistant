#!/usr/bin/env bash
# This job finishes first so GitHub can display the links during the live window.
set -euo pipefail
run="repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"
name="monitoring-$GITHUB_RUN_ATTEMPT"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for i in {1..215}; do
  id=$(gh api "$run/artifacts?name=$name" --jq '.artifacts[0].id // empty' || true)
  if [[ $id =~ ^[0-9]+$ ]]; then
    if gh api "repos/$GITHUB_REPOSITORY/actions/artifacts/$id/zip" > "$tmp/report.zip" &&
      unzip -p "$tmp/report.zip" links.json > "$tmp/links.json"; then break; fi
  fi
  if (( i % 3 == 0 )); then
    state=$(gh api "$run/attempts/$GITHUB_RUN_ATTEMPT/jobs" --jq '.jobs[] | select(.name=="K3s live checks") | .status' || true)
    if [[ $state == completed ]]; then
      echo 'K3s finished before a live preview was available.' >> "$GITHUB_STEP_SUMMARY"
      exit 0
    fi
  fi
  sleep 15
done
file="$tmp/links.json"
[[ -s $file ]] || { echo '::error::Monitoring report unavailable.'; exit 1; }
url="$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/artifacts/$id"
{
  echo '## Nova AI and monitoring'
  echo
  echo "[Download monitoring reports]($url)"
  echo
  if jq -e '.enabled == true' "$file" >/dev/null; then
    chat=$(jq -er '.chat' "$file")
    end=$(jq -er '.deadline' "$file")
    [[ $chat == https://same-late-chill.ngrok-free.dev && $end =~ ^[0-9]{10}$ ]] || exit 1
    if (( end > $(date +%s) )); then
      echo "### [Open Nova AI]($chat/)"
      echo "- [Grafana dashboard]($chat/grafana/d/rag-docs/nova-ai?from=now-15m&to=now&refresh=10s)"
      echo "- [Prometheus targets]($chat/prometheus/targets)"
      if [[ ${ENABLE_BLUE_GREEN:-false} == true ]]; then
        echo "- [Argo CD · Nova rollout]($chat/argocd/applications/argocd/nova-web)"
        echo "- [Preview release]($chat/preview/) · [Current live release]($chat/release.txt)"
        echo 'Sign in to Argo CD as operator. On the nova-web Rollout choose promote-full or abort.'
      fi
      echo
      echo 'Use username `preview` and PREVIEW_WEB_PASSWORD, then create a Nova account using PREVIEW_CHAT_KEY as the invite. Accounts expire with this preview.'
      echo
      echo "Ends by $(TZ=Asia/Kolkata date -d "@$end" '+%d %b %Y, %I:%M:%S %p IST')."
    else
      echo 'Preview ended.'
    fi
  else
    echo 'Preview unavailable. See diagnostics below.'
  fi
  echo
  echo '#### Preview tunnel diagnostics'
  echo '```'
  unzip -p "$tmp/report.zip" tunnel.txt | tail -16 || echo 'See K3s live checks.'
  echo '```'
} >> "$GITHUB_STEP_SUMMARY"
