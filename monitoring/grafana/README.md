# Monitor the assistant

Use Helm and kubectl with administrator access. Prometheus runs in the cluster. For Grafana Cloud, copy the Prometheus remote-write URL into monitoring/prometheus/values.yaml, replacing the whole URL. Use your metrics instance ID as username and a metrics-write token. Review current plan limits and data policies. From the repository root in Bash run the following.

```bash
kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
(
  set -eu
  umask 077
  folder=$(mktemp -d)
  trap 'rm -rf "$folder"' EXIT
  read -rp 'Metrics username: ' user
  read -rsp 'Metrics write token: ' token
  echo
  printf '%s' "$user" > "$folder/username"
  printf '%s' "$token" > "$folder/token"
  kubectl -n monitoring create secret generic grafana-write --from-file="$folder/username" --from-file="$folder/token"
)
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm upgrade --install observability prometheus-community/kube-prometheus-stack -n monitoring -f monitoring/prometheus/values.yaml --wait --timeout 15m
kubectl apply -f monitoring/prometheus/service-monitor.yaml
kubectl apply -f monitoring/prometheus/alerts.yaml
kubectl -n monitoring port-forward svc/observability-kube-prometh-prometheus 9090:9090
```

For in-cluster Grafana skip secret creation, remove remoteWrite and its children from values.yaml and set grafana.enabled to true. Port-forward svc/observability-grafana 3000:80 in monitoring and use the release's admin secret.

Check Targets at http://localhost:9090 for the API. Ask several questions and query rag_request_seconds_count. Import monitoring/grafana/dashboard.json into Grafana, choose the Prometheus data source and allow two scrape intervals. Only rag_ metrics are sent to the hosted service. The availability and error rules run locally. Configure an Alertmanager receiver for notifications and test it in a disposable deployment.

Token usage depends on Groq returning usage. Set both GROQ_PROMPT_USD_PER_MILLION and GROQ_COMPLETION_USD_PER_MILLION to quoted current rates in k8s/configmap.yaml under data and restart the API after applying. Without rates the estimated cost panel has no series. Rates and alerts are per deployment. Scrape availability does not prove generation works.
