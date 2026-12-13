# Kubernetes troubleshooting runbook

## CrashLoopBackOff
CrashLoopBackOff means a container repeatedly exits and Kubernetes delays successive restart attempts. Inspect the pod and events to identify the underlying reason. Review both current and previous container logs; kubectl logs --previous retrieves logs from a terminated container instance when available.

```bash
kubectl describe pod POD -n NAMESPACE
kubectl logs POD -n NAMESPACE -c CONTAINER --previous
kubectl get events -n NAMESPACE --sort-by=.lastTimestamp
```

Check application exceptions, missing configuration or files, wrong commands, failed health probes, out-of-memory termination, and dependent services. Fix the root cause before rolling out again. Avoid deleting the pod repeatedly because this can obscure useful evidence.

## ImagePullBackOff
ImagePullBackOff means Kubernetes cannot pull a container image and is retrying with increasing delays. Inspect the pod events with kubectl describe pod POD -n NAMESPACE. Verify the image repository, tag or digest, registry availability, pull credentials for a private image and node network access. Confirm that the image was published successfully and matches the node architecture. Do not bypass registry authentication or TLS.

## Service unreachable
Inspect service selectors and endpoints:
```bash
kubectl get service SERVICE -n NAMESPACE
kubectl get endpointslices -n NAMESPACE -l kubernetes.io/service-name=SERVICE
kubectl get pods -n NAMESPACE --show-labels
```
Check pod readiness, targetPort, route attachment, DNS and applicable network policies. A healthy HTTP gateway does not prove the backend is ready.

## RAG returns insufficient context
Verify that the intended corpus was indexed, its vector dimensions agree with the embedding model, and the retrieval filter accepts the same index signature. Inspect top-k scores and expected source identifiers. If evidence is weak, return a refusal rather than weakening the threshold blindly. Reingest approved documentation when it changes, evaluate retrieval again and preserve the source references.

References:
- https://kubernetes.io/docs/tasks/debug/debug-application/debug-running-pod/
- https://kubernetes.io/docs/concepts/workloads/pods/pod-lifecycle/
- https://kubernetes.io/docs/concepts/containers/images/
