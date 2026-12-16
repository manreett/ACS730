## Demo Video
* **Screencast Link (5–10 min, viewable without sign-in):** 
https://drive.google.com/file/d/1jOWXrjRyH_-_YuVVXHeOS-m7JuDHAxd9/view?usp=sharing

---

# ACS730 Final Project Report: Automated Cloud & Kubernetes Two-Service System

**Student:** Manreet Kaur (`mkaur910`)  
**Repository:** `manreett/ACS730` (`final-project/`)  
**AWS Account / Region:** `496177904282` (`us-east-1`)

---

## 1. System Architecture & Cooperating Services Across Two Runtimes

This system provisions and operates two cooperating microservices deployed across two distinct execution runtimes, automated end-to-end through GitHub Actions:

1. **Runtime 1 — AWS EC2 Backend API Service (`final-project/terraform/` + `final-project/ansible/`):**
   * **Infrastructure Provisioning (Terraform):** A reusable `web-stack` module (`final-project/terraform/modules/web-stack/`) provisions a dedicated VPC (`10.40.0.0/16`), public subnets mapped via `for_each`, Internet Gateway, public route table, least-privilege security group (HTTP port 80 open, zero inbound SSH port 22), a CloudWatch CPU utilization alarm, and an Amazon Linux 2023 EC2 instance (`t3.micro`) attached to `LabInstanceProfile`. Remote state is persisted in S3 (`acs730-tfstate-496177904282`) with encryption and native lockfile concurrency control (`use_lockfile = true`).
   * **Configuration Management (Ansible over SSM):** Rather than opening SSH port 22 or storing `.pem` keys, Ansible connects dynamically via `amazon.aws.aws_ec2` inventory and `community.aws.aws_ssm` transport to configure Nginx as a reverse proxy in front of a Python HTTP backend API service (`Backend VM Service`).

2. **Runtime 2 — Local `kind` Kubernetes Frontend Service (`final-project/app/` + `final-project/k8s/`):**
   * **Containerized Web Frontend:** A non-root Python Flask application (`appuser`, UID `10001`) packaged in a slim multi-layer container (`python:3.12-slim-bookworm`) runs inside the `final-project` namespace on the local `kind` cluster (`acs730`), exposed via a `NodePort` Service (`30080`).
   * **Real Cross-Runtime Dependency:** On every request to `/`, the Kubernetes frontend queries the live EC2 backend VM API over HTTP (`BACKEND_URL` injected via ConfigMap), aggregates both services' release versions and runtime metadata, and returns a unified JSON payload (or HTTP `502` if the EC2 backend is unreachable).

---

## 2. End-to-End CI/CD Pipeline & Merge-to-Main Automation

Two path-scoped GitHub Actions workflows enforce validation on Pull Requests and trigger automatic deployments on merge to `main`:

* **Pull Request Validation & Security Gate (`.github/workflows/final-project-ci.yml`):**
  * Runs on `pull_request` targeting `main` and acts as a **Required** branch protection check (`tfsec`).
  * Executes `terraform fmt -check -recursive`, `terraform validate` across `dev` and `prod`, `aquasecurity/tfsec-action` (`--minimum-severity HIGH`, blocking merge on any HIGH or CRITICAL finding), `kubeconform -strict -summary final-project/k8s/`, and `pytest` unit tests for the Flask frontend.
* **Merge-to-Main Automatic Deployment (`.github/workflows/final-project-deploy.yml`):**
  * Triggers automatically on `push` to `main` (zero `workflow_dispatch` triggers).
  * **Job 1 (`deploy-infra-and-vm` on `ubuntu-latest`):** Authenticates via temporary session-scoped AWS Academy credentials (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`), runs `terraform apply -auto-approve`, waits for SSM agent readiness, and runs `ansible-playbook site.yml` over SSM to converge the EC2 backend VM.
  * **Job 2 (`deploy-k8s` on `self-hosted` runner `acs730-workstation`):** Builds the frontend Docker image tagged with the immutable 12-character commit SHA (`sha-<12>`), loads it into the `kind` cluster, applies the Kubernetes manifests using a namespace-scoped ServiceAccount kubeconfig (`fp-deployer`), updates the Deployment image tag, gates on `kubectl rollout status`, and runs an HTTP smoke test against `http://localhost:30080/`.

---

## 3. Credential & Trust Model

* **Zero Long-Lived AWS Keys:** No static IAM user access keys exist in the repository or on the runner. GitHub Actions uses short-lived AWS Academy STS session credentials refreshed via `./scripts/refresh-gha-creds.sh manreett/ACS730`, while EC2 instances rely on `LabInstanceProfile` and AWS Systems Manager.
* **Least-Privilege Kubernetes & Runner Isolation:** The self-hosted runner deploys to `kind` using a dedicated namespace-scoped `ServiceAccount` (`fp-deployer`) bound via a `Role` and `RoleBinding` strictly to the `final-project` namespace (not `cluster-admin`). Pull Requests from forks cannot execute the self-hosted runner because `final-project-deploy.yml` triggers exclusively on protected `push` to `main` events.
* **Production OIDC Equivalent:** In a standard non-Academy AWS account where IAM write calls (`iam:CreateOpenIDConnectProvider`, `iam:CreateRole`) are permitted, session-scoped secrets would be replaced entirely by GitHub OIDC federation (`sts:AssumeRoleWithWebIdentity`) restricted to `"sub": "repo:manreett/ACS730:ref:refs/heads/main"`.

---

## 4. Observability & Live Monitoring Signal

Terraform provisions `aws_cloudwatch_metric_alarm.high_cpu` (`acs730-fp-dev-mkaur910-high-cpu`) in `AWS/EC2` monitoring `CPUUtilization` (`Average`, `60s` period, `2` evaluation periods, threshold `80%`, `treat_missing_data = "notBreaching"`). Once EC2 telemetry arrives, the alarm transitions out of `INSUFFICIENT_DATA` into `OK` and actively evaluates live CPU utilization.

---

## 5. Design Decision Defended & Rejected Alternative

* **Chosen Approach:** In-place configuration management of the EC2 backend instance using **Ansible over AWS Systems Manager (`community.aws.aws_ssm`)** triggered automatically on merge to `main`.
* **Rejected Alternative:** Baking a new immutable **Packer Golden AMI** on every application release and replacing the EC2 instance via Terraform.
* **Trade-Off Analysis & Justification:**
  1. **Deployment Latency:** While a pre-baked Packer Golden AMI boots faster (~31 seconds vs. ~86 seconds for a cold Terraform + Ansible build), baking a new AMI on every Pull Request merge adds 5–7 minutes of image-build overhead before Terraform can even begin replacing the instance. With Ansible over SSM, incremental application updates converge in-place on the running EC2 instance in under 30 seconds.
  2. **Security Posture:** Using `community.aws.aws_ssm` achieves zero inbound SSH exposure (port 22 remains closed in the security group) and eliminates SSH key management, matching the security benefit of a Golden AMI without custom bastion infrastructure.
  3. **Cost & Artifact Hygiene:** Re-baking AMIs on every commit creates EBS snapshots that persist after `terraform destroy` and consume AWS Academy credits. Ansible over SSM leaves zero orphaned AMI snapshots behind.

---

## 6. Evidence Artifacts (`final-project/evidence/`)

* `tfsec-scan.txt` — Output of `tfsec` showing 0 HIGH and 0 CRITICAL findings.
* `pr-ci-checks.json` — Pull Request status check rollup confirming required `tfsec` gate enforcement.
* `pipeline-merge-deploy.txt` — Full GitHub Actions execution log of `final-project-deploy` triggered by merge to `main`.
* `credential-model.txt` — Session-scoped STS identity verification and repository secret audit (zero long-lived keys).
* `kubectl-get-all.txt` — Live Kubernetes Deployment, Service, Endpoints, and Pod state in namespace `final-project`.
* `app-response.txt` — Live HTTP responses from `/healthz` and `/` proving Kubernetes-to-EC2 cross-runtime integration, plus CloudWatch alarm state (`OK`).