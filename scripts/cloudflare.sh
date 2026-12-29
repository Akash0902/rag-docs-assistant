#!/usr/bin/env bash
set -euo pipefail
[[ $1 == install ]]
dest=${2:?}
# Require exactly one mailbox, never a domain wildcard or a list.
[[ $PREVIEW_EMAIL =~ ^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$ ]] || {
  echo '::error::PREVIEW_EMAIL must be one email address.' >&2
  exit 1
}
curl -fsSL --retry 3 --max-time 45 https://api.github.com/repos/cloudflare/cloudflared/releases/latest > "$dest/release.json"
sha=$(jq -er '.assets[] | select(.name=="cloudflared-linux-amd64") | .digest | select(test("^sha256:[a-f0-9]{64}$"))' "$dest/release.json")
tag=$(jq -er '.tag_name | select(test("^[0-9]+[.][0-9]+[.][0-9]+$"))' "$dest/release.json")
curl -fsSL --retry 3 --max-time 90 "https://github.com/cloudflare/cloudflared/releases/download/$tag/cloudflared-linux-amd64" -o "$dest/cloudflared"
printf '%s  %s\n' "${sha#sha256:}" "$dest/cloudflared" | sha256sum -c -
chmod 700 "$dest/cloudflared"
"$dest/cloudflared" tunnel --help > "$dest/help" 2>&1
grep -q -- '--allowed-mail' "$dest/help" || { echo '::error::Email authentication unavailable. Refusing public access.'; exit 1; }
