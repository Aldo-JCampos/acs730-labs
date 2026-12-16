# Final Project Report

Aldo Campos, ACS730 Cloud Automation, Seneca, 2026-12-16

## Demo video
https://drive.google.com/file/d/1KeObGpX0sYuMpGDopzFQg6tOYyV-JaAl/view?usp=drive_link

## 1. Architecture overview

A small two-service system, provisioned and deployed end to end by code. The backend is an API on an EC2 VM built from a golden AMI. The frontend is a container in Kubernetes that calls the backend over the VPC private address.

```
 Developer --PR--> GitHub  (main is protected: required checks tfsec + checkov)
                      |  merge = push to main
                      v
     Self-hosted runner (workstation EC2, Amazon Linux 2023)
        docker build + kind load + kubectl as the namespaced "final-deployer"
                      |
                      v
     kind cluster "acs730"  -- frontend, 2 pods, NodePort 30080 (namespace final-project)
                      |  HTTP :8080 over the VPC private IP
                      v
     EC2 backend VM (t3.micro) from golden AMI  -- gunicorn under systemd
        ^ Terraform (Assignment 1 module, dev/staging/prod) + 2 CloudWatch alarms
```

- **Terraform** (1.10.3) reuses my Assignment 1 `web` module, extended with `ami_id`, `app_port` and `ingress_cidrs`. The dev, staging and prod layout is kept. State is in S3 (`acs730-tfstate-615313524491`, key `final-project/<env>/terraform.tfstate`) with a lock file.
- **Packer + Ansible** (Packer 1.11.2, ansible-core 2.15.3): the Assignment 2 `webserver` role, adapted to install and enable the backend as a systemd service. Golden AMI `ami-015f75af5768a65e9`. The second Ansible run reported `changed=0` (idempotent). Evidence: `config-layer.txt`.
- **Backend:** Flask under gunicorn on port 8080, with `/health` and `/api/data`. The security group allows TCP 8080 only from the VPC range (`172.31.0.0/16`). There is no port 22 and no SSH key. I reach the VM with AWS Systems Manager Session Manager. IMDSv2 is required and the root volume is encrypted.
- **Frontend:** Flask under gunicorn in a container (port 8000). It calls `BACKEND_URL/api/data` and returns `backend_reachable: true` with the backend's JSON, or a 502 with `backend_reachable: false` when the backend is down. Evidence: `app-response.txt`, `kubectl-get-all.txt`.
- **Monitoring:** two CloudWatch alarms created by the same Terraform: `acs730-final-dev-cpu-high-0` (CPUUtilization) and `acs730-final-dev-status-check-failed` (StatusCheckFailed).
- **Security gate:** `tfsec` 1.28.14 and `checkov` 3.4.3 run on every pull request and are required checks on `main`, with "do not allow bypassing" enabled, so even the repo owner cannot merge on red.
- **Deploy pipeline:** `final-project-deploy.yml` runs on the self-hosted runner on every push to `main` (never on pull requests, never manually). It builds the image tagged with the commit, loads it into the kind cluster, writes `BACKEND_URL` into a ConfigMap, applies the manifests, waits for the rollout (rolling back and failing if it does not finish), and smoke-tests that the frontend reaches the backend. Evidence: `pipeline-merge-deploy.txt`.

## 2. VM vs container: the split and why

The backend runs on an EC2 VM built from a Packer golden AMI configured by Ansible, because it is the long-lived service that benefits from a fixed, pre-baked image, an operating system I control (systemd, instance status checks) and a stable address inside the VPC, none of which a pod gives me. The frontend runs in Kubernetes because it is stateless, already containerised, and can be rebuilt, rolled out and rolled back in under a minute by the self-hosted-runner pipeline on every merge to `main`.

## 3. Credentials

No long-lived AWS keys exist in the repository, the workflows or the evidence. The pipeline uses the Learner Lab's temporary session credentials: the key id starts with `ASIA` and a session token is present. `scripts/refresh-gha-creds.sh` writes them into GitHub Actions secrets at the start of each lab session. gitleaks reports no leaks in the repository history. The Assignment 1 OIDC trust policy is the written design for how a real account would do this without stored secrets. The Learner Lab cannot create IAM roles, so it is not deployed here.

Kubernetes access uses the same least-privilege idea. The pipeline authenticates as a `final-deployer` ServiceAccount with a 24-hour token, limited to the `final-project` namespace. It can patch deployments there. It cannot delete deployments, read Secrets, create namespaces or touch nodes. Evidence: `credential-model.txt`.

## 4. One design decision defended

**Decision:** run the backend on a VM from a golden AMI (Packer + Ansible, launched by Terraform) and the frontend as a container in Kubernetes.

**Alternative considered:** run both services in Kubernetes.

**Why I chose this:** a VM gives an operating system I fully control, a systemd service, and instance-level health checks, which the status-check alarm watches. A pod provides none of these. Baking the server into an immutable image means every VM is identical and there is no configuration drift: Ansible is idempotent (second run `changed=0`) and Terraform launches that exact image. The frontend is stateless and changes often, so a container gives fast builds, rolling updates and rollback.

**Trade-off:** baking an AMI takes about seven minutes, so a backend change ships more slowly than a frontend change, and AMIs and snapshots cost a little storage until cleaned up. For a backend that changes rarely I accept that.

**Scan exceptions I justified** (each is a written comment in the module, not a weakened workflow):

| Check | Where | Reason |
|---|---|---|
| `CKV_AWS_382` / `tfsec:ignore:aws-ec2-no-public-egress-sgr` | security group egress | The VM needs outbound HTTPS for Session Manager and package repositories, and the default VPC lab has no NAT or endpoints. |
| `CKV_AWS_126` | EC2 instance | Lab-sized t3.micro; basic metrics plus the status-check alarm are enough, and detailed monitoring is billable. |
| `CKV_AWS_135` | EC2 instance | t3 instance types are EBS-optimised by default. |

The first scan also found real issues: security group rules without descriptions (`AVD-AWS-0124` / `CKV_AWS_23`) and a `0.0.0.0/0` default for the ingress variable. I fixed both instead of skipping them.

## 5. Measurements

| Measurement | Result |
|---|---|
| Cold start (delete the namespace and destroy the VM stack, then rebuild from the golden AMI with Terraform, the deployer kubeconfig, a fresh `BACKEND_URL`, and a pipeline deploy; AMI, cluster and runner kept) | **10 min 52 s** |
| Packer + Ansible build of the golden AMI | 6 min 46 s |
| Demo path rehearsal: PR opened to deploy finished | 4 min 26 s wall-clock (20:08:40Z to 20:13:06Z), of which required checks about 25 s and the deploy run 28 s; the rest was manual pauses |
| Merge to deploy started | 3 s (push-triggered) |

Merge-triggered deploy runs, all `push` on `main`, all green: `49875050747` (first deploy, PR #33), `49878362206` (evidence, PR #34), `49893984754` (rehearsal change, PR #35), `49899492351` (cold-start test, PR #36).

The evidence files describe the first deployment (instance `i-09e56449a9b3dcd0f`, private IP `172.31.17.156`). The cold start created a second one (instance `i-0952fab63b360363f`, `172.31.25.232`), and the demo video shows that second deployment.

**Cost:** the backend is a t3.micro at about $0.0104 per hour while it runs (roughly $0.25 per day). I destroy it, and delete the AMI and its snapshots, after the demo. The kind cluster and the runner live on the workstation I already pay for.

## 6. What I would do differently if I started over

- Bake the AMI in a pipeline too. Today I built it by hand once, so a backend change does not deploy on merge the way a frontend change does.
- Give the backend a stable address (an Elastic IP or private DNS name). Every rebuild changes its IP, and I have to update the `BACKEND_URL` variable.
- Run tfsec and checkov locally from the first commit. The description findings only appeared when I first scanned, and I added `__pycache__/` to `.gitignore` only after two `.pyc` files had been merged.
- Replace `kind load` and session keys with an OIDC role and a container registry, as in my Assignment 1 design, in an account where roles can be created.
- Set up branch protection earlier. My token could read it but not change it, so I finished it in the browser.

## 7. Course retrospective

The part I most want to go deeper on is policy as code and identity: the Week 8 scanners and the OIDC design. In this project they were the pieces that actually decided whether a change could ship. My next step is to take the Assignment 1 OIDC trust policy into a personal AWS account, replace the stored session credentials with it, and add the Packer build to the pipeline so the backend deploys on merge as well.

