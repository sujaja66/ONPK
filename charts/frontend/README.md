# frontend chart

Deploys the TaskList web UI. The browser talks only to this component; requests to
`/api` are forwarded server-side to the backend Service, so the backend stays internal.

## Install

```bash
helm upgrade --install tasklist-frontend charts/frontend -f charts/frontend/values-minikube.yaml
```

Name the release `tasklist-frontend`; all resources then get exactly that name.

## Resources

| Kind | Name | Purpose |
|---|---|---|
| Deployment | `tasklist-frontend` | Pods running the image, rolling update without downtime |
| Service | `tasklist-frontend` | Entry point of the application, type set by `service.type` |
| PodDisruptionBudget | `tasklist-frontend` | Keeps one pod during a node drain (only with 2+ replicas) |

## Values

| Key | Default | Description |
|---|---|---|
| `replicaCount` | `2` | Number of pods |
| `image.repository` | `sujaja/tasklist-frontend` | Image repository on Docker Hub |
| `image.tag` | `"1.0.0"` | Image version. `latest` is rejected by the schema |
| `image.pullPolicy` | `IfNotPresent` | `Always`, `IfNotPresent` or `Never` |
| `appVersion` | `"1.0.0"` | `APP_VERSION`, shown in the footer. Keep equal to `image.tag` |
| `backendUrl` | `http://tasklist-backend:8080` | `BACKEND_URL`, where `/api` is forwarded |
| `containerPort` | `3000` | `PORT` inside the container |
| `service.type` | `ClusterIP` | `ClusterIP`, `NodePort` or `LoadBalancer` |
| `service.port` | `3000` | Service port |
| `service.nodePort` | `null` | Fixed node port 30000-32767 for `NodePort` |
| `service.annotations` | `{}` | Service annotations, e.g. the NLB annotation on EKS |
| `resources` | see `values.yaml` | CPU and memory requests and limits |
| `podDisruptionBudget.enabled` | `true` | Create the PodDisruptionBudget |
| `podDisruptionBudget.minAvailable` | `1` | Pods that must stay up |
| `fullnameOverride` | `""` | Override the resource name |

All values are validated by `values.schema.json`; a wrong type, an unknown key or
`image.tag: latest` stops the install with an error.

## Environments

The Service type is the only difference between environments, so each has a small file:

| File | Environment | Service |
|---|---|---|
| `values-minikube.yaml` | minikube on your computer | `NodePort`, random port |
| `values-ec2.yaml` | minikube on the EC2 instance | `NodePort` `30080` |
| `values-eks.yaml` | Amazon EKS (bonus) | `LoadBalancer` with an AWS Network Load Balancer |
