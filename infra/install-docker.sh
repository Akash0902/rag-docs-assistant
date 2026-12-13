#!/bin/bash
set -Eeuo pipefail
export DEBIAN_FRONTEND=noninteractive
trap 'echo RAG_DOCKER_SETUP_FAILED > /dev/console' ERR
apt=(apt-get -o Acquire::Retries=5 -o DPkg::Lock::Timeout=180)
"${apt[@]}" update
"${apt[@]}" install -y ca-certificates curl openssl sudo
install -m 0755 -d /etc/apt/keyrings
curl --retry 5 -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod 0644 /etc/apt/keyrings/docker.asc
. /etc/os-release
cat > /etc/apt/sources.list.d/docker.sources <<SOURCES
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $VERSION_CODENAME
Components: stable
Architectures: amd64
Signed-By: /etc/apt/keyrings/docker.asc
SOURCES
"${apt[@]}" update
"${apt[@]}" install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
systemctl enable --now docker
docker info >/dev/null
docker compose version
docker buildx version

# Single Ubuntu amd64 node. Docker remains available for Compose.
# K3s uses its own containerd. No external gateway or load balancer.
export PATH="/usr/local/bin:$PATH"
installer=$(mktemp)
trap 'rm -f "$installer"' EXIT
curl --retry 5 -fsSL https://get.k3s.io -o "$installer"
INSTALL_K3S_CHANNEL=stable INSTALL_K3S_SYMLINK=force sh "$installer" server \
  --disable=traefik --disable=servicelb --disable=metrics-server \
  --write-kubeconfig-mode=600 --secrets-encryption
systemctl is-active --quiet k3s
until_ready() {
  for i in {1..90}; do
    if "$@" >/dev/null 2>&1; then return 0; fi
    sleep 4
  done
  echo "K3s readiness failed: $*" >&2
  return 1
}
until_ready k3s kubectl get --raw=/readyz
until_ready k3s kubectl get nodes -o name --no-headers
k3s kubectl wait --for=condition=Ready node --all --timeout=300s
until_ready k3s kubectl get sc local-path
for service in coredns local-path-provisioner; do
  until_ready k3s kubectl -n kube-system get deployment "$service"
  k3s kubectl -n kube-system rollout status deployment/"$service" --timeout=240s
done

# The SSH deployer has no Docker membership and no admin kubeconfig.
if ! id ragdeploy >/dev/null 2>&1; then
  useradd -m -s /bin/bash ragdeploy
fi
k3s kubectl apply -f - <<'YAML'
apiVersion: v1
kind: Namespace
metadata:
  name: rag-docs
  labels:
    pod-security.kubernetes.io/enforce: baseline
---
apiVersion: v1
kind: ServiceAccount
metadata:
  name: rag-deploy
  namespace: kube-system
automountServiceAccountToken: false
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: rag-deploy
  namespace: rag-docs
subjects:
- kind: ServiceAccount
  name: rag-deploy
  namespace: kube-system
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: admin
YAML
install -m 0644 /var/lib/rancher/k3s/server/tls/server-ca.crt /etc/rag-ca.crt
cat >/usr/local/sbin/rag-token <<'TOKEN'
#!/bin/bash
set -eu
exec /usr/bin/env -i PATH=/usr/local/bin:/usr/bin:/bin HOME=/root /usr/local/bin/k3s kubectl -n kube-system create token rag-deploy --duration=90m
TOKEN
chmod 0755 /usr/local/sbin/rag-token
echo 'ragdeploy ALL=(root) NOPASSWD: /usr/local/sbin/rag-token ""' >/etc/sudoers.d/ragdeploy
chmod 0440 /etc/sudoers.d/ragdeploy
visudo -cf /etc/sudoers.d/ragdeploy
sudo -u ragdeploy sudo -n /usr/local/sbin/rag-token >/dev/null

# Run this once over the existing administrator SSH connection, never in cloud-init.
cat >/usr/local/sbin/rag-setup <<'SETUP'
#!/bin/bash
set -euo pipefail
umask 077
export PATH="/usr/local/bin:$PATH"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
read -rp 'Paste the dedicated GitHub deploy PUBLIC key (ssh-ed25519 ...): ' pub
[[ "$pub" == 'ssh-ed25519 '* ]]
printf '%s\n' "$pub" > "$work/key"
ssh-keygen -lf "$work/key"
k=(k3s kubectl -n rag-docs)
if [[ -z $("${k[@]}" get secret rag-keys --ignore-not-found -o name) ]]; then
  read -rsp 'Groq API key: ' groq
  echo
  [[ -n "$groq" ]]
  printf 'GROQ_API_KEY=%s\n' "$groq" > "$work/keys"
  for name in APP_API_KEY QDRANT_READ_KEY QDRANT_WRITE_KEY CHAT_ACCESS_KEY; do
    printf '%s=%s\n' "$name" "$(openssl rand -hex 32)" >> "$work/keys"
  done
  "${k[@]}" create secret generic rag-keys --from-env-file="$work/keys"
fi
read -rp 'Private GHCR packages? Enter GitHub username or leave empty for public: ' login
if [[ -n "$login" ]]; then
  read -rsp 'GHCR read-only token: ' token
  echo
  [[ -n "$token" ]]
  mkdir "$work/docker"
  printf '%s' "$token" | docker --config "$work/docker" login ghcr.io -u "$login" --password-stdin
  "${k[@]}" create secret generic ghcr --type=kubernetes.io/dockerconfigjson \
    --from-file=.dockerconfigjson="$work/docker/config.json" --dry-run=client -o yaml |
    "${k[@]}" apply --server-side -f -
fi
install -d -m 0700 -o ragdeploy -g ragdeploy /home/ragdeploy/.ssh
printf 'restrict %s\n' "$pub" > "$work/auth"
install -m 0600 -o ragdeploy -g ragdeploy "$work/auth" /home/ragdeploy/.ssh/authorized_keys
echo 'Set GitHub variable EC2_HOST_KEY to the following public host key:'
cut -d ' ' -f1,2 /etc/ssh/ssh_host_ed25519_key.pub
SETUP
chmod 0700 /usr/local/sbin/rag-setup
echo RAG_K3S_SETUP_OK > /dev/console
echo RAG_DOCKER_SETUP_OK > /dev/console
