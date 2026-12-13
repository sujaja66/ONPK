# mongodb chart

Deploys MongoDB 7 from the official `mongo:7` image for TaskList, with its own
credentials Secret. Storage is `emptyDir`, as the assignment requires: data is lost
when the pod restarts. Production would use a StatefulSet with a PersistentVolume
or a managed database.

## Install

```bash
helm upgrade --install tasklist-mongodb charts/mongodb
```

Install it before the backend.

## Resources

| Kind | Name | Purpose |
|---|---|---|
| Secret | `tasklist-mongodb` | `username`, `password` and the full `mongo-url` for the backend |
| Deployment | `tasklist-mongodb` | One MongoDB pod, `Recreate` strategy, `emptyDir` on `/data/db` |
| Service | `tasklist-mongodb` | Internal address, always `ClusterIP`, port 27017 |

## How the password works

Leave `auth.rootPassword` empty. On the first install the chart generates a random
24 character password. On every upgrade it reads the existing Secret (Helm `lookup`)
and keeps the same password. Without this, every `helm upgrade` would create a new
password, MongoDB would keep the old one and the backend would report
`databaseConnected: false`.

If you set `auth.rootPassword` (for example with `--set` from a pipeline secret), that
value wins. Never write a real password into `values.yaml`.

## Values

| Key | Default | Description |
|---|---|---|
| `image.repository` | `mongo` | Official image |
| `image.tag` | `"7"` | MongoDB version. `latest` is rejected by the schema |
| `image.pullPolicy` | `IfNotPresent` | `Always`, `IfNotPresent` or `Never` |
| `auth.rootUser` | `root` | `MONGO_INITDB_ROOT_USERNAME` |
| `auth.rootPassword` | `""` | Empty = generated once and kept. Otherwise at least 12 characters |
| `service.port` | `27017` | Service port |
| `resources` | see `values.yaml` | CPU and memory requests and limits |
| `fullnameOverride` | `""` | Override the resource name |

All values are validated by `values.schema.json`.
