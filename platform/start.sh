#!/usr/bin/env bash
# Sourced only during a trusted K3s verification, before opening the public tunnel.
step 'Build isolated Nova frontend releases'
for color in blue green; do
  docker build --platform linux/amd64 --provenance=false -f platform/Dockerfile -t "nova-ui:$color" --build-arg "COLOR=$color" web
done
step 'Import Blue and Green into K3s'
# Stage outside the watched directory on the same filesystem. Publish only complete archives.
agent=/var/lib/rancher/k3s/agent
docker exec "$node" mkdir -p "$agent/images"
for color in blue green; do
  archive="nova-ui-$color.tar"
  docker image save --platform linux/amd64 -o "$work/$archive" "nova-ui:$color"
  docker cp "$work/$archive" "$node:$agent/$archive"
  docker exec "$node" mv "$agent/$archive" "$agent/images/$archive"
  rm -f "$work/$archive"
done
nova_images_ready() {
  kubectl --request-timeout=8s get nodes -o json |
    jq -e 'any(.items[];
      [.status.images[]?.names[]? | sub("^docker.io/library/";"") | sub("^library/";"")] as $tags |
      ($tags | index("nova-ui:blue")) != null and ($tags | index("nova-ui:green")) != null
    )' >/dev/null
}
if ! retry 180 nova_images_ready; then
  echo '::error::K3s did not report both Nova images within 180 seconds.'
  kubectl get nodes -o json | jq -r '.items[].status.images[]?.names[]? | select(contains("nova-ui"))' || true
  exit 1
fi
echo 'Verified on the K3s node: nova-ui:blue and nova-ui:green'
step 'Install Argo CD and Argo Rollouts'
curl -fsSL --retry 3 https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.7/manifests/install.yaml -o "$work/cd.yaml"
curl -fsSL --retry 3 https://github.com/argoproj/argo-rollouts/releases/download/v1.11.0/install.yaml -o "$work/roll.yaml"
echo "d66136c93d0bb5af563e5dc784dfdf1276e13a2e2dbcd559454c84ebebcfbb04  $work/cd.yaml" | sha256sum -c -
echo "8ba1b15e22b4d1a38b12893af295fa803a925ac456aac8dda97f7149fdddcffc  $work/roll.yaml" | sha256sum -c -
for ns in argocd argo-rollouts nova-web; do kubectl create namespace "$ns"; done
cdctl() { kubectl -n argocd "$@"; }
kubectl -n argo-rollouts apply --server-side -f "$work/roll.yaml" >/dev/null
cdctl apply --server-side --force-conflicts -f "$work/cd.yaml" >/dev/null
kubectl wait --for=condition=Established crd/rollouts.argoproj.io crd/applications.argoproj.io --timeout=90s
cdctl patch cm argocd-cmd-params-cm --type=merge -p '{"data":{"server.insecure":"true","server.rootpath":"/argocd","server.basehref":"/argocd"}}'
cdctl patch cm argocd-cm --type=merge -p '{"data":{"admin.enabled":"false","users.anonymous.enabled":"false","accounts.operator":"login","url":"https://same-late-chill.ngrok-free.dev/argocd"}}'
cdctl patch cm argocd-rbac-cm --type=merge -p '{"data":{"policy.default":"role:none","policy.csv":"p, operator, applications, get, nova/nova-web, allow\np, operator, projects, get, nova, allow\np, operator, applications, action/argoproj.io/Rollout/promote-full, nova/nova-web, allow\np, operator, applications, action/argoproj.io/Rollout/abort, nova/nova-web, allow"}}'
printf '%s\n' "$operator_pw" | htpasswd -niBC 10 operator | cut -d: -f2 | head -1 |
  jq -R --arg now "$(date -u +%FT%TZ)" '{stringData:{"accounts.operator.password":.,"accounts.operator.passwordMtime":$now}}' >"$work/password.json"
cdctl patch secret argocd-secret --type merge --patch-file "$work/password.json" >/dev/null
rm "$work/password.json"
cdctl rollout restart deploy/argocd-server
repo="https://github.com/$GITHUB_REPOSITORY.git"
cdctl create secret generic nova-git --from-literal=type=git --from-literal=url="$repo" --from-literal=username=x-access-token --from-file=password="$work/git-token"
rm "$work/git-token"
cdctl label secret nova-git argocd.argoproj.io/secret-type=repository
kubectl -n argo-rollouts rollout status deploy/argo-rollouts --timeout=4m
step 'Wait for Argo CD Redis'
redis_status() {
  cdctl --request-timeout=10s get pods -l app.kubernetes.io/name=argocd-redis -o json |
    jq -r '.items[] | .metadata.name as $pod |
      (.status.initContainerStatuses[]?, .status.containerStatuses[]?) |
      [$pod, .image, (.state.waiting.reason // .state.terminated.reason // "running"),
       (.state.waiting.message // "")] | @tsv' |
    sed -E 's#https?://[^[:space:]]+#<registry-url>#g'
}
redis_import() {
  local image=$1
  echo "Retrying the configured Redis image through runner Docker: $image"
  timeout 90 docker pull --platform linux/amd64 "$image" || return 1
  docker image save --platform linux/amd64 -o "$work/redis.tar" "$image" || return 1
  docker cp "$work/redis.tar" "$node:$agent/redis.tar" || return 1
  docker exec "$node" mv "$agent/redis.tar" "$agent/images/redis.tar" || return 1
  rm -f "$work/redis.tar"
  retry 60 docker exec "$node" k3s crictl inspecti "$image" >/dev/null 2>&1 || return 1
  cdctl rollout restart deploy/argocd-redis
}
if ! cdctl rollout status deploy/argocd-redis --timeout=90s; then
  redis_status || true
  # Retry only the exact image from the installed Deployment on a confirmed pull error.
  redis_image=$(cdctl get deploy argocd-redis -o json |
    jq -r '.spec.template.spec.containers[0] | select(.imagePullPolicy=="IfNotPresent") | .image')
  if [[ -n $redis_image && $redis_image != -* ]] &&
     cdctl get pods -l app.kubernetes.io/name=argocd-redis -o json |
       jq -e --arg img "$redis_image" 'any(.items[].status.containerStatuses[]?;
          .image==$img and (.state.waiting.reason=="ImagePullBackOff" or .state.waiting.reason=="ErrImagePull"))' >/dev/null; then
    redis_import "$redis_image" || echo '::warning::Docker fallback incomplete. Waiting for Kubernetes retries.'
  fi
  if ! cdctl rollout status deploy/argocd-redis --timeout=150s; then
    redis_status || true
    echo '::error::Argo CD Redis unavailable. Check the image and waiting reason above before retrying.'
    exit 1
  fi
fi
step 'Wait for Argo CD servers'
for target in deploy/argocd-repo-server deploy/argocd-server statefulset/argocd-application-controller; do
  cdctl rollout status "$target" --timeout=5m
done
cdctl port-forward --address 127.0.0.1 svc/argocd-server 18082:80 >"$work/argo.log" 2>&1 &
tunnels+=("$!")
step 'Sync Blue from the exact Git commit'
cdctl apply -f - <<YAML
apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata:
  name: nova
spec:
  sourceRepos: ["$repo"]
  destinations:
    - namespace: nova-web
      server: https://kubernetes.default.svc
  namespaceResourceWhitelist:
    - {group: "", kind: Service}
    - {group: argoproj.io, kind: Rollout}
---
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: nova-web
spec:
  project: nova
  source:
    repoURL: "$repo"
    targetRevision: "$GITHUB_SHA"
    path: platform/chart
    helm:
      parameters:
        - {name: color, value: blue}
  destination: {namespace: nova-web, server: https://kubernetes.default.svc}
  ignoreDifferences:
    - group: ""
      kind: Service
      jsonPointers: [/spec/selector/rollouts-pod-template-hash]
    - group: argoproj.io
      kind: Rollout
      jsonPointers: [/spec/paused]
  syncPolicy:
    automated: {prune: false, selfHeal: true}
    syncOptions: [RespectIgnoreDifferences=true]
YAML
lane() { [[ $(curl --max-time 4 -fs "http://127.0.0.1:$1/release.txt") == "$2" ]]; }
blue_ready() {
  cdctl get application nova-web -o json | jq -e '.status.sync.status=="Synced" and .status.health.status=="Healthy"' >/dev/null &&
  lane 18080 blue && lane 18081 blue
}
retry 300 blue_ready
step 'Stage Green and confirm promotion is paused'
cdctl patch application nova-web --type=json -p '[{"op":"replace","path":"/spec/source/helm/parameters/0/value","value":"green"}]'
green_ready() {
  kubectl -n nova-web get rollout nova-web -o json | jq -e 'any(.status.pauseConditions[]?; .reason=="BlueGreenPause")' >/dev/null &&
  lane 18080 blue && lane 18081 green
}
retry 300 green_ready
sed '/^http {/r platform/cookies.conf
/proxy_set_header Authorization/a\        proxy_set_header Cookie $nova_upstream_cookie;
/location \/ { proxy_pass http:\/\/127.0.0.1:18501; }/{
r platform/router.conf
d
}' nginx/nginx.conf > "$work/bg.conf"
grep -q '18082' "$work/bg.conf"
router_config="$work/bg.conf"
