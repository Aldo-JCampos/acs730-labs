# Assignment 2: Configuration Management Automation with Ansible and Packer

## Introduction
I built the same web server two ways and measured both. The first path uses a dynamic inventory (`amazon.aws.aws_ec2`, selecting instances by tag), an Ansible role (`webserver`), and a GitHub Actions workflow that runs the role right after `terraform apply`. The second path bakes the same role into a golden AMI with Packer and launches an instance from it. I worked inside the AWS Academy constraints: short-lived session credentials (refreshed into a GitHub environment, `Assignment2_staging`, before each pipeline run), no IAM writes (the pre-existing `LabInstanceProfile` is attached to the instances), and a $50 budget (everything was destroyed after measuring). The end state, an instance serving the ACS730 landing page on port 80, is reached two ways from one role. All evidence is in `assignment2/evidence/`.

## Connection method (Task 4)
I chose Option A, Ansible over SSM (`community.aws.aws_ssm`).

- **No inbound port 22 at all.** The security group allows only port 80, so there is nothing to scope, leak or forget to close. The Terraform security group has no port 22 rule, and the pre-submit grep finds "port 22" only in comments, the Packer log and this report.
- **Same credentials the workflow already uses.** SSM authenticates with the session-scoped AWS credentials stored in the `Assignment2_staging` environment, so there is no SSH private key to create, store as a secret, or rotate.
- **Runner addresses change every run.** A GitHub-hosted runner has a different public IP each time, so an SSH rule would have had to be `0.0.0.0/0` on port 22.
- **Why not Option B (ephemeral key pair):** it needs more moving parts (generate a key, register it, inject it, delete it), a cleanup-on-failure step so a failed run does not leave a key behind, and it still requires port 22 to be reachable from the runner.

The cost of Option A is that the converge step has to wait until the SSM agent on a new instance is online. The workflow does this with a retry loop around `ansible ping` before it runs the playbook.

## What I built
- **Terraform** (`assignment2/terraform/main.tf`): an S3 backend, a security group (port 80 in), and N web instances (Amazon Linux 2023, `t3.micro`) tagged `Lab=assignment2`, `Role=web`. A separate golden instance is created only when `golden_ami_id` is set and is tagged `Lab=assignment2-golden`, so the two paths can never select each other.
- **Dynamic inventory** (`assignment2/ansible/inventory/assignment2.aws_ec2.yml`): selects running instances by the `Lab=assignment2` tag, uses the instance id as the host name, and groups hosts by their `Role` tag into `role_web` (`inventory-graph.txt`).
- **Role** (`assignment2/ansible/roles/webserver`, created with `ansible-galaxy init`): `tasks/` (install packages, create an unprivileged service account, create the application directory, render the landing page, install the systemd unit, enable and start the service), `defaults/`, `handlers/` (restart the service) and two Jinja2 templates, `index.html.j2` and `acs730-web.service.j2` (`role-tree.txt`, `template-rendered.txt`). `site.yml` applies the role to `role_web`.
- **Workflow** (`.github/workflows/assignment2.yml`): scoped to `assignment2/**`. A push runs `terraform plan` only; a manual run with `apply=true` runs `terraform apply` and then the converge step. The green run is in `pipeline-run.png`.
- **Packer** (`assignment2/packer/web.pkr.hcl`): an `amazon-ebs` build from the latest Amazon Linux 2023 image that runs the same `site.yml` through the Ansible provisioner. Packer's temporary security group allows port 22 only from the workstation's own address (`/32`, via `temporary_security_group_source_public_ip`), not from the internet (`packer-build.txt`, `ami-describe.json`, `golden-ami.png`).

## Idempotency proof (Task 3)
Two consecutive runs of the playbook against the two inventory-selected instances, with nothing edited in between (`idempotency-run1.txt`, `idempotency-run2.txt`):

- **Run 1:** `ok=8 changed=6 failed=0` on both hosts. The six changes are the service account, application directory, landing page, systemd unit, service enable and start, and the restart handler.
- **Run 2:** `ok=7 changed=0 failed=0` on both hosts.

Run 2 is clean because every task describes a desired state and checks the real state before acting: packages use `state: present` (not `latest`), files and directories are only rewritten when their content or mode differs, and the service is restarted only through a handler, which fires only when a template actually changed. That is also why run 2 has one fewer task result than run 1: the handler never ran.

## Measurements (Task 6)
**Clock positions (the same for both):**
- t0 = the instance `LaunchTime` reported by EC2.
- t1 = the first HTTP 200 from `curl` against the instance's public address on port 80.

| Path | Launch to first 200 |
|---|---|
| Terraform + Ansible converge on boot | 78 seconds |
| Golden AMI | 21 seconds |

Both come from `measure.sh` (`boot-to-ready-ansible.txt`: 06:54:40Z to 06:55:58Z; `boot-to-ready-golden.txt`: 08:03:42Z to 08:04:03Z). The numbers are from one run each, so they show the size of the difference, not a tight average. Two costs sit outside these numbers. The pipeline job took 2m06s in total, because the runner also installs its tools and runs `terraform init` and `plan` before any instance exists (`terraform apply` itself took 22 s, the converge step 1m11s). The golden path required a one-off Packer build of 4m34s.

## Comparison and recommendation (Task 7)
**Where the time moved.** The 57-second difference between the two launch times is the configuration work: package install, service account, templates and service start. On the Ansible path that work runs on every instance, every time one is launched, after the instance is already up. On the golden path it ran once, inside the 4m34s build, and each launch only has to boot an image that is already configured. So the cost did not disappear; it moved from every launch to the one build. The build breaks even after roughly five launches (about 274 s of build time against about 57 s saved per launch), and every scale-out event after that is faster.

**Patching a running fleet.** With converge-on-boot, a patch is a role change plus a re-run of the same playbook against the running instances, in place (the idempotency proof shows that re-run is safe). With golden AMIs, a patch means building a new image and replacing the instances. Nothing is changed in place, so every instance in a group is identical, but the replacement is slower and needs a rollout process.

**When an upstream package changes.** A converge-on-boot instance installs whatever the package repository serves at that moment, so a new instance can differ from its siblings and from what was tested, and nobody reviewed that change. The golden AMI is frozen: it keeps working the same way until I rebake it, which also means it will not pick up security fixes by itself, and rebaking becomes my job.

**Recommendation.** For a team that deploys dozens of times a day, or runs an autoscaling group where instances must be ready in seconds, I would use the golden AMI. A 57-second saving on every scale-out, plus identical and reviewed instances, outweighs a build step that runs once per change. For a team that deploys once a month, or runs a handful of long-lived boxes, converge-on-boot (or just the role run in place) is simpler: there is no image pipeline or AMI cleanup to maintain, and a minute of start-up time rarely matters. Since both paths use the same role, I would not have to choose permanently.

## Conclusion
I would adopt a hybrid and keep a single role as the source of truth. For fleets that scale out frequently, the role is baked into an AMI by Packer, so launches take about 20 seconds and every instance is identical. For long-lived hosts, or while developing the role, the same role runs through the dynamic inventory over SSM, with no SSH port and no stored key. In both cases the connection stays on SSM, and the role stays idempotent, so it can be re-run as a safe check at any time. The measured 78 versus 21 seconds supports the golden image where launch speed matters, but it comes with a build step and a rebake duty, which only pay off when instances are launched often.

## Evidence index
| File | Shows |
|---|---|
| inventory-graph.txt | dynamic inventory found the tagged instances |
| role-tree.txt | role layout |
| template-rendered.txt | the template rendered on the host |
| idempotency-run1.txt / idempotency-run2.txt | first converge (changed=6), then changed=0 |
| pipeline-run.png | green run: apply step then converge step |
| packer-build.txt | the Packer build log |
| ami-describe.json / golden-ami.png | the golden AMI exists |
| boot-to-ready-ansible.txt / boot-to-ready-golden.txt | the two timings (78 s and 21 s) |
| cleanup-check.txt | the account was clean after teardown (no instances, AMIs, snapshots or volumes left from this assignment) |
