# Lab 7 — Kubernetes Fundamentals and CI/CD to Kubernetes

## 1. Pinned Tool Versions
This lab pins **`kubectl` v1.31.1**, **`kind` v0.24.0**, and **`kubeconform` v0.8.0**. Tool versions are pinned so the client CLI, the local Kubernetes node image, and the CI schema validator agree on API versions and strict field schemas; an unpinned `kubectl` or validator introduces version skew warnings, rejected API calls, or silent schema drift between local runs and GitHub Actions.

## 2. Why `kind` on EC2 Instead of Amazon EKS
Running `kind` on our existing EC2 workstation is an explicit cost decision rather than a permissions restriction—`eks:CreateCluster` is permitted in this AWS Academy account. However, AWS Academy provides a non-renewable $50 budget for the entire term, and an Amazon EKS control plane bills ~$0.10/hour (~$73/month) around the clock before counting worker nodes. Running `kind` inside Docker containers on the EC2 workstation incurs $0.00 in additional cluster fees while still exercising real Kubernetes API objects, RBAC, probes, and rolling updates.

## 3. What a Label Selector Does
In Kubernetes, a Deployment's `spec.selector.matchLabels` (`app: acs730-lab4`) tells the controller which Pods belong to it, while a Service's `spec.selector` independently selects which Pod IPs are added to its `Endpoints` object—neither selector is inherited from the other. If the Deployment's selector mismatches its Pod template labels, the Deployment spawns Pods endlessly without recognizing them; if the Service's selector mismatches the Pod labels, `kubectl get endpoints` shows `<none>` and requests hang or fail.

## 4. Why a GitHub-Hosted Runner Cannot Reach the Cluster
A GitHub-hosted runner (`ubuntu-latest`) is an ephemeral VM inside GitHub's cloud with no network route to our `kind` cluster. The `kind` API server listens on `127.0.0.1` inside a Docker container on our EC2 workstation behind an AWS Security Group, with no public DNS name or inbound port exposed—so there is no network path for a GitHub-hosted VM to connect to. By contrast, `lab7-ci.yml` runs on `ubuntu-latest` because `kubeconform` only validates static YAML files offline and never contacts a cluster.

## 5. Self-Hosted Runner Security Risk, Mitigations, and Residual Risk
- **Threat:** A self-hosted runner executes the workflow defined in the triggering commit directly on our workstation as `ec2-user`, inheriting `docker` group privileges, `~/.kube`, and the EC2 `LabRole` instance profile; if triggered on `pull_request`, any external contributor opening a fork PR could execute arbitrary commands on our workstation.
- **Mitigations Applied:** `lab7-deploy.yml` triggers strictly on `push` to `main` (never `pull_request`), GitHub repository Actions settings enforce *Require approval for all external contributors*, Kubernetes access is restricted to the namespace-scoped `lab7-deployer` `ServiceAccount` (`~/.kube/lab7-deployer.conf`) rather than `cluster-admin`, and the runner is stopped and deregistered at the end of the lab.
- **Residual Risk:** Anyone with push access to `main` (including an attacker who compromises my GitHub account credentials) still achieves arbitrary code execution on the workstation as `ec2-user` with `docker` membership (effectively root on the host) and full `LabRole` AWS permissions; reducing this further would require running an ephemeral, single-job runner on an isolated host separate from the workstation.

## Implementation & Operations Summary
- **Rebuilding from Scratch (`lab7/scripts/create-cluster.sh`):** Recreates the `acs730` `kind` cluster from `lab7/kind-cluster.yaml` (mapping host `127.0.0.1:30080` to container `30080`), builds and `kind load`s `acs730-lab4:v1`, applies `namespace.yaml` first (because `kubectl apply -f lab7/k8s/` processes files alphabetically and would otherwise apply `configmap.yaml` before `lab7` exists), applies the remaining manifests, and waits for rollout completion.
- **Pinned Tag (`v1`) & `kind load`:** Using `v1` instead of `latest` ensures deterministic rollbacks and keeps `imagePullPolicy: IfNotPresent` from defaulting to `Always`. Because the `kind` control-plane container has its own containerd image store separate from the host Docker daemon, pods stay in `ErrImagePull`/`ImagePullBackOff` until `kind load docker-image` copies the image into the node.
- **`NodePort` vs. `LoadBalancer`:** `service.yaml` uses `type: NodePort` on port `30080` because `kind` has no cloud controller manager to provision external load balancers; `type: LoadBalancer` leaves `EXTERNAL-IP` stuck at `<pending>` indefinitely.
- **Scaling (`week09-scaling.txt`):** Scaling `deployment/acs730-lab4` from 2 replicas to 4 (`READY 2/2` before, `READY 4/4` after) added two new pods while leaving the existing two pods running without restart.
- **RBAC Scope (`week10-auth-can-i.txt`):** `kubectl auth can-i` confirmed `yes` for `patch deployments` in `lab7` and `no` for `delete deployments`, `get secrets` in `lab7`, `create namespaces`, and `delete nodes`. The deployer can update `ConfigMaps` without reading `Secrets`, while pods still receive `APP_TOKEN` because the node's `kubelet` resolves `secretKeyRef` under its own node credentials at pod startup.
- **Rollout Gate & Rollback (`week10-deploy-red.*` & `week10-rollout-undo.txt`):** `kubectl rollout status --timeout=120s` runs as its own step after `kubectl set image` so a failed readiness probe (`/not-a-real-path`) fails the pipeline instead of reporting a false green after `set image` returns. Running `kubectl rollout undo` as `lab7-deployer` restored the previous ReplicaSet (`READY 2/2` and `/healthz` probe), and committing the fix to `main` ensured future deploys did not reapply the broken manifest.

## Experiments

### Experiment 1: ConfigMap Update Without Pod Restart
- **Prediction:** Editing `LOG_LEVEL` from `info` to `debug` in `lab7/k8s/configmap.yaml` and running `kubectl apply` will update the ConfigMap object in etcd, but existing pods will continue reporting `LOG_LEVEL=info` until the Deployment is restarted.
- **Observation:** After applying `LOG_LEVEL: "debug"`, `kubectl -n lab7 exec deploy/acs730-lab4 -- printenv LOG_LEVEL` still printed `info` because `envFrom` environment variables are injected only when a container starts. Running `kubectl -n lab7 rollout restart deployment/acs730-lab4` replaced the pods and updated `printenv LOG_LEVEL` to `debug` (reverted back to `info` afterward).

### Experiment 2: Deleting All Pods Under a Deployment
- **Prediction:** Deleting all running pods matching `app=acs730-lab4` will not leave the Deployment at zero pods; the ReplicaSet controller will immediately schedule replacement pods to match `spec.replicas`.
- **Observation:** Running `kubectl -n lab7 delete pod -l app=acs730-lab4` terminated the active pods, and within seconds `kubectl -n lab7 get pods` showed new pods spun up automatically by the ReplicaSet to maintain the declared replica count.
