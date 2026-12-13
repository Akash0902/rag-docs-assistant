# Cluster deployment

Run commands from the repository root in Bash with kubectl, OpenSSL and the intended cluster context. For EKS complete [infrastructure setup](../infra/README.md), use an authenticated administrator role session and run the following.

```bash
aws eks update-kubeconfig --name rag-docs --region ap-south-1
kubectl config current-context
kubectl get nodes
bash scripts/cluster-setup.sh eks
```

Adjust the region if needed. Verify EBS CSI is running and enable NetworkPolicy enforcement in the VPC CNI or another compatible plugin before deploying. A policy object alone cannot enforce isolation. The demo permits internal Qdrant HTTP. Use encrypted transport for sensitive data. Setup prompts for the Groq key and generates separate random keys. Existing rag-keys are preserved. Keep secrets.example.yaml as a reference only.

For private GHCR packages use a read-only package token with access to both images. On a trusted Linux administrator machine with Docker CLI, create a pull secret once.

```bash
(
  set -eu
  export DOCKER_CONFIG=$(mktemp -d)
  trap 'rm -rf "$DOCKER_CONFIG"' EXIT
  read -rp 'GitHub username: ' user
  read -rsp 'Package reader token: ' token
  echo
  printf '%s' "$token" | docker login ghcr.io -u "$user" --password-stdin
  grep -q '"auth":' "$DOCKER_CONFIG/config.json" || { echo 'Use an inline Docker config without a credential helper.'; exit 1; }
  kubectl -n rag-docs create secret generic ghcr --type=kubernetes.io/dockerconfigjson --from-file=.dockerconfigjson="$DOCKER_CONFIG/config.json"
)
```

Run Application CI on main. Copy both full digest references from its summary into Deploy to EKS on main. The workflow waits for Qdrant, indexes into a release collection, rolls out the API and chat, and runs an authenticated refusal test. After a successful deployment set AUTO_DEPLOY_EKS=true for automatic releases from main. Anyone able to deploy arbitrary images can access workload credentials. Protect main and review workflow edits.

## Minikube alternative

On a Docker-capable Linux machine with Minikube installed, adequate memory and Docker access for the non-root user, use the following. Increase EC2 capacity if needed. Use a clean context and check that the default storage provisioner is active.

```bash
minikube start --driver=docker --cni=calico --cpus=2 --memory=4096
kubectl config current-context
bash scripts/cluster-setup.sh minikube
tag=$(git rev-parse --short HEAD)
docker build --target api -t rag-api:$tag .
minikube image load rag-api:$tag
docker build --target chat -t rag-chat:$tag .
minikube image load rag-chat:$tag
API_IMAGE=rag-api:$tag CHAT_IMAGE=rag-chat:$tag bash scripts/deploy.sh minikube
```

Commit changes before using a new tag. The same deploy script supports EKS with exported API_IMAGE and CHAT_IMAGE digests and argument eks.

## Access and recovery

```bash
kubectl -n rag-docs get pods,svc,pvc,jobs
bash scripts/smoke-test.sh
kubectl -n rag-docs port-forward svc/chat 8501:8501
```

Open http://127.0.0.1:8501. In a separate private terminal an administrator can retrieve the chat password with `kubectl -n rag-docs get secret rag-keys -o jsonpath='{.data.CHAT_ACCESS_KEY}' | base64 -d`. Keep it out of logs and screenshots. Confirm a real cited answer. Check failed ingestion with `kubectl -n rag-docs logs job/ingest` and scheduling with `kubectl -n rag-docs get events --sort-by=.lastTimestamp`.

For rollback inspect `kubectl -n rag-docs rollout history deployment/api` and repeat for chat. Select known good revisions for both and run `API_REVISION=2 CHAT_REVISION=3 bash scripts/rollback.sh` with your numbers. Retain the associated Qdrant collections. Restore any changed ConfigMap or Secret separately. Recheck a cited answer. Optional hpa.yaml files require metrics-server. Configure session affinity for multiple chat replicas.

## Optional HTTPS

Use a domain you control. Configure cloud load balancer support and subnet discovery first. Install compatible [Gateway API CRDs and NGINX Gateway Fabric](https://docs.nginx.com/nginx-gateway-fabric/install/helm/) in nginx-gateway with GatewayClass nginx. Install [cert-manager](https://cert-manager.io/docs/installation/helm/) with CRDs and config.enableGatewayAPI=true after gateway CRDs exist.

1. Replace docs.example.com in gateway/ files and ops@example.com in certificate.yaml. Check the intended account and DNS zone.
2. Apply `kubectl apply -f k8s/gateway/gateway.yaml`. Check `kubectl -n rag-docs get gateway docs` and point DNS at its load balancer. Ensure port 80 is reachable for HTTP-01 and 443 for HTTPS.
3. Run `kubectl apply -f k8s/gateway/certificate.yaml` and `kubectl -n rag-docs wait --for=condition=Ready certificate/docs --timeout=10m`.
4. Run `kubectl apply -f k8s/gateway/httproute.yaml`. Inspect route acceptance and test HTTPS and chat WebSockets. The route exposes only chat. Use stronger identity controls before public use.
