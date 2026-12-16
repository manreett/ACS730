# Demo Video
- **Screencast Link (5–10 min, viewable without sign-in):** `PASTE_YOUR_VIDEO_LINK_HERE_AFTER_RECORDING`

---

# ACS730 Final Project Report: Automated Cloud & Kubernetes Two-Service System

## 1. System Architecture & Cooperating Services Across Two Runtimes

This system provisions and operates two cooperating services deployed across two distinct execution runtimes, automated end-to-end through GitHub Actions:

1. **Runtime 1 — AWS EC2 Backend API Service (`final-project/terraform/` + `final-project/ansible/`):**
   - **Infrastructure Provisioning (Terraform):** A reusable `web-stack` module (`final-project/terraform/modules/web-stack/`) provisions a dedicated VPC (`10.40.0.0/16`), public subnets mapped via `for_each`, Internet Gateway, public route table, least-privilege security group, CloudWatch CPU alarm, and an Amazon Linux 2023 EC2 instance (`t3.micro`) attached to `LabInstanceProfile`. Remote state is stored in S3 (`acs730-tfstate-496177904282`) with encryption and native lockfile concurrency control (`use_lockfile = true`).
   - **Configuration Management (Ansible over SSM):** Rather than opening SSH port 22 or storing `.pem` keys, Ansible connects dynamically via `amazon.aws.aws_ec2` inventory and `community.aws.aws_ssm` transport to configure Nginx as a reverse proxy in front of a Python HTTP backend API service (`Backend VM Service`).

2. **Runtime 2 — Local `kind` Kubernetes Frontend Service (`final-project/app/` + `final-project/k8s/`):**
   - **Containerized Web Frontend:** A non-root Python Flask application (`appuser`, UID `10001`) packaged in a slim multi-layer container (`python:3.12-slim-bookworm`) runs inside the `final-project` namespace on the local `kind` cluster (`acs730`), exposed via a `NodePort` Service (`30080`).
   - **Real Cross-Runtime Dependency:** On every request to `/`, the Kubernetes frontend queries the live EC2 backend VM API over HTTP (`BACKEND_URL` injected via `ConfigMap`), aggregates both services' release versions and runtime metadata, and returns a unified JSON payload (or HTTP `502` if the EC2 backend is unreachable).

---

## 2. End-to-End CI/CD Pipeline & Merge-to-Main Automation

Two GitHub Actions workflows enforce validation on Pull Requests and trigger automatic deployments on merge to `main`:

- **Pull Request Gate (`.github/workflows/final-project-ci.yml`):**
  - Triggered automatically on `pull_request` targeting `main` when files under `final-project/**` change.
  - Executes `terraform fmt -check -recursive` and `terraform validate` across `dev` and `prod`, runs **`tfsec --minimum-severity HIGH`** (blocking merge on any unresolved `HIGH` or `CRITICAL` finding), validates Kubernetes manifests with `kubeconform -strict -summary`, and executes `pytest` unit tests for the Flask frontend.
- **Automatic Merge-to-Main Deployment (`.github/workflows/final-project-deploy.yml`):**
  - Triggered automatically on `push` to `main` (without manual `workflow_dispatch`).
  - **Job 1 (`deploy-infra-and-vm` on `ubuntu-latest`):** Authenticates using short-lived session-scoped AWS Academy credentials, runs `terraform apply -auto-approve` in `final-project/terraform/dev`, and executes `ansible-playbook -i inventory/aws_ec2.yml site.yml` over SSM to update the EC2 backend service.
  - **Job 2 (`deploy-k8s` on `self-hosted`):** Builds the frontend Docker image tagged with the immutable commit SHA (`sha-${GITHUB_SHA::12}`), loads it into the `kind` cluster (`kind load docker-image`), applies the Kubernetes manifests using a namespace-scoped `ServiceAccount` kubeconfig (`/home/ec2-user/.kube/fp-deployer.conf`), rolls out the new image via `kubectl set image` + `kubectl rollout status`, and verifies end-to-end HTTP connectivity across both tiers.

---

## 3. Security Controls & Hardening Posture

- **Zero SSH Port 22 & Zero Stored Keys:** Inbound security group rules permit only HTTP (`80`) and ephemeral/cluster access; administrative configuration runs exclusively over AWS Systems Manager (`community.aws.aws_ssm`) using IAM instance profile credentials (`LabInstanceProfile`).
- **EC2 & S3 Hardening (`tfsec` Gate):** The EC2 instance enforces IMDSv2 (`http_tokens = "required"`) and root EBS volume encryption at rest (`encrypted = true`). The optional S3 artifact bucket enforces `aws_s3_bucket_public_access_block` across all four public-access flags and `AES256` server-side encryption. Intentional architectural exceptions (public HTTP ingress/egress and public subnet IP assignment for the web tier) are documented with signed `# tfsec:ignore:<RULE-ID>` annotations including justification, author, and date.
- **Least-Privilege Kubernetes & Container Execution:** The frontend container runs as a dedicated non-root user (`appuser`), and the self-hosted runner deploys using a namespace-scoped `Role` and `RoleBinding` (`fp-deployer`) rather than cluster-admin credentials.

---

## 4. Live Monitoring Signal

- **CloudWatch Metric Alarm (`acs730-fp-dev-mkaur910-high-cpu`):** Defined declaratively in Terraform (`aws_cloudwatch_metric_alarm.high_cpu`), monitoring `AWS/EC2` `CPUUtilization` for the live backend instance over 60-second periods (`threshold = 80%` for 2 consecutive evaluation periods).
- **Operational Verification:** Once the EC2 instance boots and emits real `CPUUtilization` telemetry, the alarm transitions out of `INSUFFICIENT_DATA` into `OK`, providing an actionable, live health signal visible in both the AWS CloudWatch console and CLI (`aws cloudwatch describe-alarms`).

---

## 5. Design Decision Defended: Mutable Configuration via Ansible over SSM vs. Immutable Packer Golden AMIs

**Decision:** For the EC2 backend tier in this system, I chose **in-place configuration management using Ansible over AWS Systems Manager (SSM)** rather than baking a new **Packer Golden AMI** on every application release.

### Trade-Off Analysis Across Concrete Factors
1. **Deployment Latency on Routine Releases:** Baking a fresh Golden AMI with Packer requires launching a temporary builder EC2 instance, installing OS packages, running Ansible provisioners, stopping the instance, and snapshotting the EBS root volume—adding **5–7 minutes** of build latency before Terraform can even replace the running EC2 instance. With Ansible over SSM against an already-provisioned Amazon Linux 2023 instance, application and Nginx configuration updates converge idempotently in **~25–30 seconds**.
2. **AWS Academy Budget & Snapshot Accumulation:** Each Packer build creates a persistent EBS snapshot and AMI artifact that incurs ongoing storage charges unless pruned by separate lifecycle scripts. In a fixed **$50 AWS Academy Learner Lab budget**, configuring the base AL2023 image in-place avoids snapshot bloat and eliminates temporary builder instance runtime.
3. **Security & Credential Simplicity:** Because Ansible connects via `community.aws.aws_ssm` over AWS's control plane using the instance's `LabInstanceProfile`, no SSH port 22, bastion host, or temporary SSH key pairs are required—matching the zero-SSH security model of a Packer build while keeping the pipeline fast.
4. **Acknowledged Trade-Off (When Packer Wins):** In-place Ansible configuration accepts slightly slower cold-boot times (~90 seconds when provisioning a brand-new EC2 instance from scratch) and carries minor configuration drift risk over long uptimes compared to immutable Golden AMIs (~30–45 second boot from pre-baked image). For a high-scale auto-scaling fleet doing dozens of horizontal scale-out events per hour, Packer Golden AMIs would be the superior choice; for a single-instance backend service iterating rapidly on PR merges, Ansible over SSM provides faster feedback and lower cost.

---

## 6. Conclusion

Integrating Terraform, Ansible over SSM, Docker, and `kind` Kubernetes under a two-stage GitHub Actions pipeline demonstrates how infrastructure provisioning, configuration management, and container orchestration reinforce one another. Enforcing `tfsec` and `kubeconform` on Pull Requests prevents misconfigurations before merge, while automated merge-to-main execution across GitHub-hosted and least-privilege self-hosted runners delivers repeatable, auditable deployments across both cloud VMs and Kubernetes workloads.
