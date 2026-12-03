# ACS730 Assignment 2 — Configuration Management Automation with Ansible and Packer

**Student:** Manreet Kaur (`mkaur910`)  
**Repository:** `manreett/ACS730`  
**AWS Account:** `496177904282` (`us-east-1`)  

---

## Introduction

This report evaluates and contrasts two foundational cloud configuration management patterns on AWS: **mutable post-provisioning configuration (Terraform + Ansible)** and **immutable pre-baked machine images (Packer + Terraform)**. Rather than relying on hardcoded host lists or ad-hoc shell scripts, the post-provisioning pipeline uses Terraform (`>= 1.10.0`) with S3 remote state locking (`acs730-tfstate-496177904282`) to provision tagged Amazon Linux 2023 EC2 instances, discovers them dynamically via the `amazon.aws.aws_ec2` inventory plugin (`tag:Project = acs730-a2`, `tag:Role = web`), and converges them end-to-end with an idempotent `webserver` Ansible role containing `tasks/`, `defaults/`, `handlers/`, and a Jinja2 template (`index.html.j2`).

To quantify the operational trade-offs between configuring instances after launch versus baking software into the image ahead of time, the identical Nginx web server configuration was packaged as a Packer Golden AMI (`ami-07705e5f27e8e6af3`) and benchmarked from `terraform apply` invocation to live HTTP 200 readiness.

---

## Task 4 — GitHub Actions Connection Method Justification (AWS SSM vs. Ephemeral SSH)

**I chose Option A: Ansible over AWS Systems Manager (`community.aws.aws_ssm`) rather than Option B (ephemeral per-run SSH key pairs).**

1. **Zero Inbound Attack Surface:** With `community.aws.aws_ssm`, the EC2 security group (`acs730-a2-web-sg`) only opens TCP port 80 for HTTP web traffic and leaves TCP port 22 completely closed. Option B still requires temporarily opening port 22 on the security group and managing SSH daemon reachability over the public internet.
2. **Unified Session-Scoped IAM Authentication:** Both Terraform and Ansible authenticate through the exact same temporary STS credentials (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`) configured once in `.github/workflows/assignment2.yml`, while the EC2 instance authenticates via its attached `LabInstanceProfile`. File transfers for Ansible modules ride over the existing encrypted S3 state bucket (`acs730-tfstate-496177904282`), eliminating out-of-band SSH key generation, `aws ec2 import-key-pair` calls, and `if: always()` key cleanup steps.
3. **Elimination of Credential Drift & Key Leakage:** Because no SSH key pair is ever generated, imported, or stored in GitHub Secrets, there is zero risk of a failed cleanup job leaving orphaned EC2 key pairs in the AWS account or exposing private key material in runner memory.

---

## Task 6 — Launch-to-Ready Boot-Time Comparison

Both approaches were benchmarked cleanly from an empty Terraform state (`terraform destroy` between runs) on `t3.micro` instances in `us-east-1`, measuring wall-clock elapsed seconds from the start of `terraform apply` until `curl -fsS http://<public-ip>/` returned HTTP 200:

| Metric / Stage | Flow A: Terraform + Ansible (Stock AL2023) | Flow B: Packer Golden AMI (`ami-07705e5f27e8e6af3`) |
| :--- | :--- | :--- |
| **Base / Target AMI** | Stock Amazon Linux 2023 (`ami-000d209a4fc9822c4`) | Pre-baked Golden AMI (`ami-07705e5f27e8e6af3`) |
| **Post-Launch Configuration** | SSM Agent registration + `ansible-playbook` (`dnf install nginx`, Jinja2 template, `systemctl enable --now nginx`) | None (Nginx and `index.html` pre-installed and enabled at image build time) |
| **Total Launch-to-HTTP-200 Time** | **86 seconds** | **31 seconds** |
| **Speed Improvement** | Baseline | **55 seconds faster (64.0% reduction / 2.77x speedup)** |

### Empirical Analysis
* **Why Flow A took 86 seconds:** After EC2 provisioning (~15 seconds), the instance had to finish OS boot, register its SSM Agent as `Online` with the Systems Manager control plane, establish an SSM session over S3, download package metadata via `dnf`, install 7 Nginx RPM packages, render the Jinja2 template, and reload the service.
* **Why Flow B took 31 seconds:** Because `dnf -y update`, `dnf -y install nginx`, `index.html` creation, and `systemctl enable nginx` were already executed once during `packer build`, the EC2 instance served HTTP 200 immediately as soon as the Linux kernel and `systemd` finished booting—cutting launch-to-ready latency by 55 seconds.

---

## Task 7 — Deployment Frequency Recommendation: Dozens of Deploys/Day vs. Once/Month

**For a team deploying dozens of times per day, I recommend the immutable Packer Golden AMI pipeline (Flow B) paired with Terraform; for a team deploying once per month, I recommend mutable post-provisioning configuration with Terraform + Ansible (Flow A).**

### 1. Team Deploying Dozens of Times per Day → Packer Golden AMI + Terraform
* **Fast, Predictable Rollouts & Auto Scaling:** At dozens of deployments per day, saving 55 seconds per instance (31s vs. 86s) compounds across every rolling deployment and Auto Scaling Group (ASG) scale-out event. Pre-baked AMIs boot directly into a verified state without waiting on external package repositories (`dnf`) or SSM session establishment during traffic spikes.
* **Elimination of External Runtime Dependencies & Configuration Drift:** Every instance launched from a versioned AMI (`ami-07705e5f27e8e6af3`) is bit-for-bit identical. High-frequency teams cannot afford a mid-day deployment failing because an upstream RPM mirror timed out or a package version shifted between morning and afternoon releases.
* **Instant Rollbacks:** Reverting a bad release requires only changing `custom_ami_id` in Terraform back to the previous known-good AMI ID—taking ~31 seconds rather than writing and testing reverse-migration Ansible tasks.
* **Amortized Build Cost:** Although `packer build` takes ~3.5 minutes upfront to bake an image, building once in CI and launching dozens of identical instances amortizes that build time across every rollout.

### 2. Team Deploying Once per Month → Terraform + Ansible
* **Lower Image Maintenance & Storage Overhead:** Maintaining a Packer pipeline, pruning stale AMIs, and managing backing EBS snapshots every month adds unnecessary operational complexity and ongoing EBS snapshot storage costs when servers rarely change.
* **In-Place Security Patching Without Rebuilds:** A team deploying once per month still needs weekly OS security patches between application releases. With Ansible + dynamic inventory (`aws_ec2`), operators can run an idempotent playbook (`changed=0` when already compliant) against existing running instances in seconds without replacing EC2 instances or rebuilding AMIs.
* **Rapid Iteration on Configuration Changes:** Tweaking a Jinja2 template (`index.html.j2`) or Nginx configuration variable takes ~15 seconds via `ansible-playbook` over SSM, avoiding a multi-minute Packer bake cycle for minor configuration updates.

---

## Conclusion

Combining Terraform's declarative infrastructure provisioning with Ansible's tag-driven dynamic inventory (`amazon.aws.aws_ec2`), structured role layout (`tasks/`, `defaults/`, `handlers/`, `templates/`), and zero-SSH SSM transport (`community.aws.aws_ssm`) produced a repeatable, idempotent (`changed=0` on consecutive runs) post-provisioning pipeline. Benchmarking that mutable workflow (86 seconds launch-to-ready) directly against an immutable Packer Golden AMI (31 seconds launch-to-ready) confirmed that pre-baking eliminates post-boot package installation latency and external repository dependencies at the cost of an upfront image build step—making Golden AMIs ideal for high-frequency, auto-scaled workloads and Ansible ideal for low-frequency deployments requiring lightweight in-place management.