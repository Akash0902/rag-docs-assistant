#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
trap 'echo RAG_DOCKER_SETUP_FAILED > /dev/console' ERR
apt=(apt-get -o Acquire::Retries=5 -o DPkg::Lock::Timeout=180)
"${apt[@]}" update
"${apt[@]}" install -y ca-certificates curl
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
echo RAG_DOCKER_SETUP_OK > /dev/console
