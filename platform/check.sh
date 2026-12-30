# Verify both release endpoints, login, application scope and application read access.
step 'Verify protected Argo CD console and release routes'
base=http://127.0.0.1:28501
public_check() { curl -fsS --config "$work/web.conf" --max-time 12 "$@"; }
for path in argocd/ preview/ release.txt; do
  [[ $(curl -sS -o /dev/null -w '%{http_code}' "$base/$path") == 401 ]]
done
[[ $(public_check "$base/release.txt") == blue ]]
[[ $(public_check "$base/preview/release.txt") == green ]]
public_check "$base/argocd/" > "$work/console"
grep -qi 'argo cd\|argocd' "$work/console"
printf '%s' "$operator_pw" | jq -Rs '{username:"operator",password:.}' |
  public_check -H 'Content-Type: application/json' --data-binary @- "$base/argocd/api/v1/session" |
  jq -er '.token | select(length>10) | "cookie = \"argocd.token=\(.)\""' >"$work/session"
unset operator_pw
argo_get() { public_check --config "$work/session" "$base/argocd/api/v1/$1"; }
argo_get applications/nova-web | jq -e '.spec.project=="nova"' >/dev/null
rm "$work/session"
echo 'Blue active, Green paused. Argo CD operator sign-in and application read verified.'
