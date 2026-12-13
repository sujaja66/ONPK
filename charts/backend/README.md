# backend chart

Deploys the TaskList REST API. It is reachable only inside the cluster (Service type
`ClusterIP`) at `http://tasklist-backend:8080`.

## Install

Install the `mongodb` chart first: it creates the Secret with `MONGO_URL`.

```bash
helm upgrade --install tasklist-backend charts/backend
```

## Resources

| Kind | Name | Purpose |
|---|---|---|
| Deployment | `tasklist-backend` | API pods, rolling update without downtime |
| Service | `tasklist-backend` | Internal address for the frontend, always `ClusterIP` |
| PodDisruptionBudget | `tasklist-backend` | Keeps one pod during a node drain (only with 2+ replicas) |

## Environment variables in the pod

| Variable | Source |
|---|---|
| `PORT` | `containerPort` |
| `APP_VERSION` | `appVersion` |
| `MONGO_DB` | `mongo.database` |
| `INSTANCE_NAME` | the pod name (Downward API `metadata.name`) |
| `MONGO_URL` | Secret `mongo.existingSecret`, key `mongo.secretKey`. Never a ConfigMap, never a value in git |

## Values

| Key | Default | Description |
|---|---|---|
| `replicaCount` | `2` | Number of pods |
| `image.repository` | `sujaja/tasklist-backend` | Image repository on Docker Hub |
| `image.tag` | `"1.0.0"` | Image version. `latest` is rejected by the schema |
| `image.pullPolicy` | `IfNotPresent` | `Always`, `IfNotPresent` or `Never` |
| `appVersion` | `"1.0.0"` | `APP_VERSION`, returned by `/api/info`. Keep equal to `image.tag` |
| `containerPort` | `8080` | `PORT` inside the container |
| `mongo.database` | `todos` | `MONGO_DB` |
| `mongo.existingSecret` | `tasklist-mongodb` | Secret holding the connection string |
| `mongo.secretKey` | `mongo-url` | Key in that Secret |
| `service.port` | `8080` | Service port |
| `probes.livenessPath` | `/healthz` | Liveness probe path |
| `probes.readinessPath` | `/healthz` | Readiness probe path |
| `resources` | see `values.yaml` | CPU and memory requests and limits |
| `podDisruptionBudget.enabled` | `true` | Create the PodDisruptionBudget |
| `podDisruptionBudget.minAvailable` | `1` | Pods that must stay up |
| `fullnameOverride` | `""` | Override the resource name |

All values are validated by `values.schema.json`.
