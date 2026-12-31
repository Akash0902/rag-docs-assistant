# Verify both release endpoints, login, application scope and application read access.
step 'Verify protected Argo CD console and release routes'
base=http://127.0.0.1:28501
public_check() { curl -fsS --config "$work/web.conf" --max-time 12 "$@"; }
step 'Check password protection and Blue/Green release routes'
for path in argocd/ preview/ release.txt; do
  [[ $(curl -sS -o /dev/null -w '%{http_code}' "$base/$path") == 401 ]]
done
[[ $(public_check "$base/release.txt") == blue ]]
[[ $(public_check "$base/preview/release.txt") == green ]]
step 'Check Argo CD console HTML'
public_check "$base/argocd/" > "$work/console"
grep -qi 'argo cd\|argocd' "$work/console"
step 'Check Argo CD operator login'
printf '%s' "$operator_pw" | jq -Rs '{username:"operator",password:.}' |
  public_check -H 'Content-Type: application/json' --data-binary @- "$base/argocd/api/v1/session" >"$work/login.json"
jq -er '.token | select(type=="string" and length>10) | "cookie = \"argocd.token=\(.)\""' "$work/login.json" >"$work/session"
rm -f "$work/login.json"
unset operator_pw
argo_get() { public_check --config "$work/session" "$base/argocd/api/v1/$1"; }
step 'Check Argo CD operator read access'
argo_get applications/nova-web >"$work/application.json"
jq -e '.spec.project=="nova"' "$work/application.json" >/dev/null
rm "$work/session"
echo 'Blue active, Green paused. Argo CD operator sign-in and application read verified.'
