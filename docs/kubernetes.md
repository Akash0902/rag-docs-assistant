# Kubernetes: Deployments, Services and rollout

## Deployment and rolling updates
A Kubernetes Deployment declares a desired number of replicas for an application and manages ReplicaSets. When the pod template changes, a typical rolling update creates new pods and gradually removes old ones according to maxSurge and maxUnavailable. Readiness probes determine whether new pods can receive traffic. A Deployment is not a database storage mechanism.

Inspect progress:
```bash
kubectl get deployments,pods -n rag-docs
kubectl rollout status deployment/backend -n rag-docs
kubectl rollout history deployment/backend -n rag-docs
```
Verify an image rollout and its readiness rather than assuming that kubectl apply means the application is healthy.

## ClusterIP Service
A ClusterIP Service provides a stable internal virtual IP and DNS name for a set of selected pods. It forwards traffic to ready endpoints and is normally reachable only within the cluster. It does not authenticate callers by itself. Use a private ClusterIP Service for FastAPI and Qdrant; expose the approved frontend through the gateway rather than making every service public.

## Gateway API and HTTPS
A GatewayClass identifies a gateway controller, a Gateway defines listeners, and an HTTPRoute matches HTTP requests and forwards them to Kubernetes Services. For this project NGINX Gateway Fabric is the controller. HTTPS listeners reference certificates issued or managed by cert-manager. Verify DNS, certificate trust, route attachment and backend connectivity. Do not disable certificate verification.

## Persistent storage
A PersistentVolumeClaim requests storage from a matching PersistentVolume or dynamic provisioner. A volume mount connects the storage to a pod at an application-specific path. Qdrant needs persistent storage for its index. A PVC alone does not prove backups, high availability or restart persistence. Test persistence by stopping and recreating the workload without deleting the claim.

## Health probes
A readiness probe determines whether an application should receive traffic. A liveness probe checks whether a process needs restarting. A startup probe can give a slow-starting model sufficient time before liveness begins. Avoid treating temporary upstream outages as a reason for endless container restarts.

References:
- https://kubernetes.io/docs/concepts/workloads/controllers/deployment/
- https://kubernetes.io/docs/concepts/services-networking/service/
- https://kubernetes.io/docs/concepts/storage/persistent-volumes/
- https://gateway-api.sigs.k8s.io/
