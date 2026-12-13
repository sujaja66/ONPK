# TaskList on Kubernetes in AWS – ONPK 2026/27

The TaskList application (frontend, backend, MongoDB) packaged as container images,
deployed with Helm charts, built and delivered by a Tekton CI/CD pipeline, and
running in AWS on infrastructure created with Terraform.

![TaskList running on the EC2 instance](docs/screenshots/app-on-ec2.png)

*The application on EC2 (`http://<public_ip>:30080`). The footer shows the database
connection, frontend (`web`) and backend (`api`) versions, and the backend pod that
answered.*

## Architecture

```
 browser ──► frontend :3000 ──► backend :8080 ──► mongodb :27017
             Service: NodePort   Service: ClusterIP  Service: ClusterIP
             (only one exposed)  (internal)          (internal)
             2+ replicas         2+ replicas         1 replica, emptyDir
```

Only the frontend is reachable from outside. It forwards `/api` to the backend on the
server side, so the backend address is configuration (`BACKEND_URL`), not code.

| Component | Image | Port | Depends on |
|---|---|---|---|
| frontend | `sujaja/tasklist-frontend` (Node.js 20) | 3000 | backend |
| backend | `sujaja/tasklist-backend` (Node.js 20) | 8080 | mongodb |
| mongodb | `mongo:7` (official, unchanged) | 27017 | – |

## Repository structure

```
backend/, frontend/   application source (unchanged) + Dockerfile + .dockerignore + package-lock.json
charts/               Helm charts: frontend, backend, mongodb (+ values-*.yaml per environment)
tekton/               CI/CD pipeline: RBAC, Tasks, Pipeline; tekton/run/ = one pipeline run
terraform/            AWS infrastructure: VPC, Security Group, EC2 with minikube
```

## Requirements

Docker, minikube, kubectl, Helm 4, Terraform ≥ 1.10, AWS CLI, an AWS account (region
`eu-central-1`), a Docker Hub account with an access token, this repository public on GitHub.

---

## 1. Containerization

Two images, built from `backend/Dockerfile` and `frontend/Dockerfile`:

```bash
docker build -t sujaja/tasklist-backend:1.0.0 backend
docker build -t sujaja/tasklist-frontend:1.0.0 frontend
docker push sujaja/tasklist-backend:1.0.0
docker push sujaja/tasklist-frontend:1.0.0
```

| Requirement | How it is met |
|---|---|
| Official base image, Node.js 20+ | `FROM node:20-alpine` |
| Only production dependencies | `npm ci --omit=dev` with a committed `package-lock.json` (reproducible builds) |
| Only the component's code | explicit `COPY` of `server.js` (and `public/`), never `COPY . .` |
| Declares the port | `EXPOSE 8080` / `EXPOSE 3000` |
| Starts automatically | `CMD ["node", "server.js"]` |
| No configuration or credentials | no `ENV` at all; everything comes from environment variables at runtime |
| Not root (bonus) | `USER node` (uid 1000) |
| Stops cleanly | `tini` as PID 1 forwards SIGTERM to Node.js: stop takes ~0.1 s instead of 10 s (30 s in Kubernetes) |

**Bonus measurements** (backend image, Docker 29, legacy builder, average of 3 runs)

| Measurement | Result |
|---|---|
| Rebuild after a code change, `package*.json` + `npm ci` before `COPY server.js` (our Dockerfile) | **1.0 s**: `npm ci` layer taken from cache |
| Rebuild after a code change, `COPY . .` before `npm ci` | **2.6 s**: `npm ci` runs again on every change |
| Image size, `COPY . .` **without** `.dockerignore` (local `node_modules` present) | **223 MB** |
| Image size, `COPY . .` **with** `.dockerignore` | **207 MB** (−16 MB) |
| Our Dockerfile (explicit `COPY`, plus `tini`) | 208 MB |
| Base image `node:20-alpine` | 192 MB |

The backend has only two dependencies, so the time saved per build is small here (1.6 s),
but it grows with the dependency tree: a real project with hundreds of packages saves
minutes. With the explicit `COPY` lines in our Dockerfiles, `.dockerignore` does not change the
image size; it keeps the build context small and stops local `node_modules` (built
for another OS) from ever reaching the image.

Tags follow semantic versioning: `1.0.0`, plus the moving tags `1.0` and `1`.
`latest` is never used.

## 2. Helm charts

Three charts in `charts/`, one per component. Each has `README.md` (all values
described), `NOTES.txt` (how to reach it), `values.schema.json` (validation) and the
standard `app.kubernetes.io/*` labels on every resource.

Install order (local minikube):

```bash
helm upgrade --install tasklist-mongodb  charts/mongodb
helm upgrade --install tasklist-backend  charts/backend
helm upgrade --install tasklist-frontend charts/frontend -f charts/frontend/values-minikube.yaml
minikube service tasklist-frontend --url
```

### Service type per environment

The frontend Service type is a value (`service.type`), never hardcoded in a template.
Each environment is one small file:

| File | Environment | Service type |
|---|---|---|
| `values-minikube.yaml` | minikube on a workstation | `NodePort` |
| `values-ec2.yaml` | minikube on EC2 | `NodePort` 30080 |
| `values-eks.yaml` | Amazon EKS (bonus) | `LoadBalancer` (NLB annotation) |

### Sensitive data

| Data | Where it lives | Where it never is |
|---|---|---|
| MongoDB user + password | Secret `tasklist-mongodb`, created by the mongodb chart | values.yaml in git, ConfigMap, logs |
| `MONGO_URL` | same Secret, key `mongo-url`; backend reads it with `secretKeyRef` | ConfigMap, values in git |
| Docker Hub token | Secret `dockerhub-creds` created with `kubectl` | pipeline definitions, git |

The MongoDB password is generated on the first install. On every upgrade the chart reads
the existing Secret (`lookup`) and keeps the password. Without this, each `helm upgrade`
would generate a new password, MongoDB would keep the old one and the backend would
report `databaseConnected: false`.

### High availability

- frontend and backend run 2+ replicas, spread over nodes when possible (anti-affinity)
- rolling updates with `maxUnavailable: 0`: no downtime during a deploy
- liveness and readiness probes on `/healthz`: broken pods are restarted and get no traffic
- PodDisruptionBudgets keep at least one pod during a node drain
- **Known limitation:** MongoDB is a single pod with `emptyDir`, as the assignment
  requires. Data is lost when that pod restarts. Production would use a StatefulSet
  with persistent storage, or a managed database.

### Bonus

- `values.schema.json` in every chart: wrong types, unknown keys, an invalid Service
  type or `image.tag: latest` stop the install (`helm lint charts/frontend --set image.tag=latest` fails)
- resource requests and limits for every container
- liveness and readiness probes
- pods run as non-root with a read-only root filesystem and no Linux capabilities

### Verification

All three charts deployed, then checked through the frontend and from inside the cluster:

```console
$ kubectl run lbtest --rm -i --restart=Never --image=curlimages/curl -- \
    sh -c 'for i in 1 2 3 4; do curl -s http://tasklist-backend:8080/api/info; echo; done'
{"version":"1.0.1","instance":"tasklist-backend-5f8b5b979f-z2vz2","databaseConnected":true}
{"version":"1.0.1","instance":"tasklist-backend-5f8b5b979f-2qrp8","databaseConnected":true}
{"version":"1.0.1","instance":"tasklist-backend-5f8b5b979f-z2vz2","databaseConnected":true}
{"version":"1.0.1","instance":"tasklist-backend-5f8b5b979f-z2vz2","databaseConnected":true}
```

- the status line says *connected*; adding, completing and deleting a task works
- `databaseConnected: true` survives `helm upgrade` (the password is kept, see above)
- requests are spread over the backend replicas: the `instance` changes

**Observation:** in the browser the footer may show the same backend pod for a while.
Kubernetes Services balance per TCP **connection**, not per request, and the frontend
reuses its keep-alive connection to the backend. New connections (as above, or after a
frontend restart) land on different pods.

## 3. CI/CD (Tekton)

**Why Tekton:** it runs inside the cluster, so the whole CI/CD cycle works locally in
minikube without exposing anything to the internet or giving an outside service access
to the cluster. The pipeline is a set of Kubernetes resources, described in the same
YAML as the rest of the solution.

**Why kaniko:** a pod has no Docker daemon, so `docker build` cannot run there. kaniko
builds the image in user space without privileged access. The original Google project
was archived in June 2025; the pipeline uses the maintained fork `martizih/kaniko`.

```
fetch-source ──► build-backend  ──┐
             └─► build-frontend ──┴─► deploy (helm upgrade --install × 3)
```

| File | Content |
|---|---|
| `tekton/00-rbac.yaml` | ServiceAccount `tasklist-pipeline` (with the Docker Hub Secret), Role + RoleBinding: only what Helm needs, only in this namespace |
| `tekton/10-task-git-clone.yaml` | clones the repository |
| `tekton/20-task-kaniko-build-push.yaml` | builds and pushes one image |
| `tekton/30-task-helm-deploy.yaml` | deploys the three charts |
| `tekton/40-pipeline.yaml` | connects the tasks |
| `tekton/run/pipelinerun.yaml` | one run: repository, version, workspaces |

Setup (once per cluster):

```bash
kubectl apply -f https://infra.tekton.dev/tekton-releases/pipeline/previous/v1.19.0/release.yaml
kubectl create secret docker-registry dockerhub-creds \
  --docker-server=https://index.docker.io/v1/ \
  --docker-username=sujaja --docker-password=<ACCESS TOKEN>
kubectl apply -f tekton/
```

Every run (raise `version` in `tekton/run/pipelinerun.yaml` first):

```bash
kubectl create -f tekton/run/pipelinerun.yaml
```

- **Versioning:** each run gets a semantic version (`1.0.1`, `1.0.2`, …). The same
  value is the image tag and `APP_VERSION`, so the page footer proves which build runs.
  A new tag also forces Kubernetes to pull the new image; with `latest` the pipeline
  would finish green while the old version keeps running.
- **Cluster access:** the pipeline deploys into the cluster it runs in, using the
  ServiceAccount token and RBAC. There is no kubeconfig in the repository.
- **Secrets:** the Docker Hub access token is only in the `dockerhub-creds` Secret, never
  in a pipeline file. The deploy script does not echo values.

**Verification** (local minikube, run `tasklist-ci-cd-run-87mhx`)

Before the run, version `1.0.0` was deployed by hand with Helm:

```console
$ curl -s localhost:18080/api/info      # kubectl port-forward svc/tasklist-frontend 18080:3000
{"version":"1.0.0","instance":"tasklist-backend-7974d49ffc-46mq8","databaseConnected":true}
```

Pipeline run with `version: "1.0.1"`, all four tasks green in ~40 s:

```console
$ kubectl get taskruns -l tekton.dev/pipelineRun=tasklist-ci-cd-run-87mhx
NAME                                      SUCCEEDED   REASON
tasklist-ci-cd-run-87mhx-fetch-source     True        Succeeded
tasklist-ci-cd-run-87mhx-build-backend    True        Succeeded
tasklist-ci-cd-run-87mhx-build-frontend   True        Succeeded
tasklist-ci-cd-run-87mhx-deploy           True        Succeeded
```

After the run, the new image tag is in the cluster and the app reports the new version.
The pod name changed too (`…7974d49ffc…` → `…5f8b5b979f…`): new ReplicaSet, new pods.

```console
$ kubectl get deploy -o custom-columns=NAME:.metadata.name,IMAGE:.spec.template.spec.containers[0].image
NAME                IMAGE
tasklist-backend    docker.io/sujaja/tasklist-backend:1.0.1
tasklist-frontend   docker.io/sujaja/tasklist-frontend:1.0.1
tasklist-mongodb    mongo:7

$ curl -s localhost:18080/api/info
{"version":"1.0.1","instance":"tasklist-backend-5f8b5b979f-2qrp8","databaseConnected":true}
```

**Lesson learned:** the first pipeline run failed in the deploy task with
`Error: repo charts not found`. The pipeline clones the repository from GitHub, and the
`charts/` folder had not been pushed yet. Build and deploy only see what is in git, not
what is on the workstation.

## 4. Cloud (AWS, Terraform)

Basic path: one EC2 instance with minikube.

```
Internet ─► Internet Gateway ─► public subnet 10.0.1.0/24 ─► EC2 m7i-flex.large (Ubuntu 24.04)
                                                               └─ minikube ─► NodePort 30080 ─► frontend
Security Group: SSH 22 and TCP 30080, only from my public IP (/32)
```

| Resource | Purpose |
|---|---|
| VPC module (`terraform-aws-modules/vpc/aws`) | VPC 10.0.0.0/16, public subnet, Internet Gateway, route table; no NAT Gateway (not needed, costs money) |
| `aws_security_group` + rules | only SSH and the app port, only from my IP, found automatically |
| `aws_key_pair` | my public SSH key |
| `aws_instance` | m7i-flex.large (2 vCPU / 8 GB), 30 GB disk, IMDSv2 – see *Instance type* below |
| `user_data.sh.tftpl` | installs Docker, kubectl, minikube, Helm; starts minikube; deploys the charts. No manual step after `terraform apply` |

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # set repo_url
terraform init
terraform apply
# wait 5-10 minutes, then open the "app_url" output
terraform destroy                              # when finished
```

Three things must be true for the app to open on EC2: the Service is `NodePort`
(`values-ec2.yaml`), the Security Group allows port 30080, and minikube publishes the
port on the instance interface (`minikube start --ports=30080:30080`).

**Costs:** the EC2 instance is billed per hour. Run `terraform destroy` after the
presentation and check in the console that no instance is left.

### Instance type

The assignment suggests `t3.medium`. The AWS account is on the new free plan, which
only allows free-tier instance types, and the first `terraform apply` failed:

```
api error InvalidParameterCombination: The specified instance type is not eligible for Free Tier.
```

The free-tier types in `eu-central-1` were listed with
`aws ec2 describe-instance-types --filters Name=free-tier-eligible,Values=true`.
Only two meet minikube's minimum of 2 vCPU and 4 GB: `c7i-flex.large` (4 GB) and
`m7i-flex.large` (8 GB). minikube alone is started with 3 GB, so 4 GB would leave almost
nothing for the OS and Docker; `m7i-flex.large` was chosen. It is the `instance_type`
default and can be changed in `terraform.tfvars`.

### Result

![terraform apply output](docs/screenshots/terraform-apply.png)

*`terraform apply` prints the public IP and the application URL (the allowed CIDR, my
own IP address, is blurred).* A few minutes later `user_data` has installed the tools,
started minikube and deployed the charts; the application is the one in the screenshot
at the top of this README.

**Lesson learned:** `user_data` runs only on the **first boot** of an instance. The first
instance was created before the charts were pushed to GitHub, so its setup ended with
`Error: repo charts not found`. Rebooting does not help; the fix was
`terraform apply -replace=aws_instance.minikube`, which creates a fresh instance that
runs the setup again.

## Bonus points done

- [x] semver image tags, non-root container, `.dockerignore`
- [x] `values.schema.json`, resource requests/limits, liveness/readiness probes
- [x] Terraform `user_data`: instance ready with no manual step
- [ ] pipeline started automatically by a Git push
- [ ] GitOps (Flux / Argo CD)
- [ ] Terraform state in S3 with locking
- [ ] Amazon EKS
