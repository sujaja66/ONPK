# TaskList on Kubernetes in AWS – ONPK 2026/27

The TaskList application (frontend, backend, MongoDB) packaged as container images,
deployed with Helm charts, built and delivered by a Tekton CI/CD pipeline, and
running in AWS on infrastructure created with Terraform.

<!-- TODO: put a screenshot of the running application here, showing the footer -->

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

**Bonus measurements** <!-- TODO: fill in your own numbers -->

| Measurement | Result |
|---|---|
| 2nd build after a code change, dependencies copied before code | TODO s (`npm ci` taken from cache) |
| 2nd build after a code change, `COPY . .` before `npm ci` | TODO s (`npm ci` runs again) |
| Image size, `COPY . .` without `.dockerignore` (local `node_modules` present) | TODO MB |
| Image size, `COPY . .` with `.dockerignore` | TODO MB |

With the explicit `COPY` lines in our Dockerfiles, `.dockerignore` does not change the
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

<!-- TODO: screenshot of the footer with two different backend instance names after scaling to 3 replicas -->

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

**Verification** <!-- TODO: screenshots -->

1. Footer before the run: frontend `1.0.0`, backend `1.0.0`
2. Small change, push, run the pipeline with version `1.0.1`
3. After the run: footer shows `1.0.1` for both; Docker Hub has tag `1.0.1`
4. During the rollout the instance name switches between old and new pods

## 4. Cloud (AWS, Terraform)

Basic path: one EC2 instance with minikube.

```
Internet ─► Internet Gateway ─► public subnet 10.0.1.0/24 ─► EC2 t3.medium (Ubuntu 24.04)
                                                               └─ minikube ─► NodePort 30080 ─► frontend
Security Group: SSH 22 and TCP 30080, only from my public IP (/32)
```

| Resource | Purpose |
|---|---|
| VPC module (`terraform-aws-modules/vpc/aws`) | VPC 10.0.0.0/16, public subnet, Internet Gateway, route table; no NAT Gateway (not needed, costs money) |
| `aws_security_group` + rules | only SSH and the app port, only from my IP, found automatically |
| `aws_key_pair` | my public SSH key |
| `aws_instance` | t3.medium (minikube needs 2 vCPU / 4 GB), 30 GB disk, IMDSv2 |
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

<!-- TODO: screenshot of the app opened via the EC2 public IP -->

## Bonus points done

<!-- TODO: tick what you finished -->
- [x] semver image tags, non-root container, `.dockerignore`
- [x] `values.schema.json`, resource requests/limits, liveness/readiness probes
- [x] Terraform `user_data`: instance ready with no manual step
- [ ] pipeline started automatically by a Git push
- [ ] GitOps (Flux / Argo CD)
- [ ] Terraform state in S3 with locking
- [ ] Amazon EKS
