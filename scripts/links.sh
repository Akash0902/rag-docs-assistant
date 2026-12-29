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
  echo '## RAG assistant and monitoring'
  echo
  echo "[Download monitoring reports]($url)"
  echo
  if jq -e '.enabled == true' "$file" >/dev/null; then
    grafana=$(jq -er '.grafana' "$file")
    prom=$(jq -er '.prometheus' "$file")
    end=$(jq -er '.deadline' "$file")
    for host in "$grafana" "$prom"; do
      [[ -z $host || $host =~ ^https://[a-z0-9-]+\.trycloudflare\.com$ ]] || exit 1
    done
    [[ $end =~ ^[0-9]{10}$ ]] || exit 1
    if (( end > $(date +%s) )); then
      echo '> Registered tunnels. DNS and public access may still be pending. Check the live diagnostics before entering credentials.'
      echo
      chat=$(jq -r '.chat // empty' "$file")
      if [[ -n $chat ]]; then
        [[ $chat =~ ^https://[a-z0-9-]+\.trycloudflare\.com$ ]] || exit 1
        echo "### [Open RAG Assistant]($chat/)"
        if jq -e '.chat_auth == "password"' "$file" >/dev/null; then
          echo 'Browser login uses username `preview` and PREVIEW_WEB_PASSWORD. Then enter PREVIEW_CHAT_KEY inside the app.'
        else
          echo 'Verify your email, then enter the chat access key.'
        fi
      elif jq -e '.chat_requested' "$file" >/dev/null; then
        echo 'Chat unavailable. The public endpoint failed its checks.'
      else
        echo 'Chat disabled. Configure PREVIEW_CHAT_KEY and PREVIEW_GROQ_KEY before the next run.'
      fi
      echo
      if [[ -n $grafana ]]; then
        echo "- [Open Grafana dashboard]($grafana/d/rag-docs/devops-docs-assistant?from=now-15m&to=now&refresh=10s)"
      else
        echo '- Grafana unavailable. Public checks failed.'
      fi
      if [[ -n $prom ]]; then
        echo "- [Open Prometheus targets]($prom/targets)"
      else
        echo '- Prometheus unavailable. Public checks failed.'
      fi
      echo
      echo "Monitoring requires an email PIN. Links expire **$(TZ=Asia/Kolkata date -d "@$end" '+%d %b %Y, %I:%M:%S %p IST')** or when K3s stops, whichever comes first."
    else
      echo 'Preview expired. Use the report above.'
    fi
  else
    echo 'Reports only. Add the PREVIEW_EMAIL repository secret to enable live links.'
  fi
} >> "$GITHUB_STEP_SUMMARY"
