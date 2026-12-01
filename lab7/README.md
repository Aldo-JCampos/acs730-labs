# Lab 7: Kubernetes with kind (Weeks 9 and 10)

All work is in lab7/. The cluster is kind running on the EC2 workstation. The image is the Lab 4 image,
tag v1: no new application code this lab.

## Tool versions

kubectl v1.31.1, kind v0.24.0 and kubeconform v0.8.0 (installed with ./scripts/install-lab-tools.sh lab7).
They are pinned on purpose. An unpinned kubectl against a kind node image built for a different minor
version produces skew warnings and, eventually, API calls that do not exist, and a pinned kubeconform
means my local -strict check and the CI check cannot disagree. Pinning is what makes "it worked for me"
a usable sentence.

## Why kind on EC2 and not EKS

This is a cost decision, not a permissions one: eks:CreateCluster is permitted in this account.
The Learner Lab gives $50 for the whole term. An EKS control plane costs $0.10 per cluster-hour
(about $2.40 a day, about $73 a month at 730 hours) whether or not anything is deployed on it, so the
control plane alone is more than the entire $50 budget in under three weeks, before a single worker node,
load balancer or NAT gateway. kind runs the control plane as a Docker container on a machine I already
pay for, so it adds no per-cluster charge. The only extra cost is resizing the workstation from t3.micro
($0.0104 per hour) to t3.large ($0.0832 per hour): about $0.073 more per hour, roughly $1.75 a day, and only
while the instance is running. I stop the instance whenever I am not working, and resize it back to t3.micro
at the end.

## What a label selector does

The Deployment's selector.matchLabels is how it recognises its own pods, and the Service's selector is an
independent match that decides which pod IPs end up in its Endpoints; neither is inherited from the other.
If the Deployment's selector and its pod template labels disagree, the API server rejects the Deployment
or it creates pods it does not believe are its own. If only the Service selector is wrong, everything reports
healthy but kubectl get endpoints shows `<none>` and requests hang, because the Service forwards to nothing.

## Recreating everything from nothing

./lab7/scripts/create-cluster.sh deletes any old acs730 cluster, creates a new one from lab7/kind-cluster.yaml,
builds acs730-lab4:v1 and loads it into the node, applies namespace.yaml on its own first, then applies the
rest of lab7/k8s/. The Namespace goes first because kubectl applies a folder in filename order, so
configmap.yaml and deployment.yaml would be sent before namespace.yaml exists and fail with "namespaces lab7
not found".

## Why v1 and not latest, and why kind load

The tag is v1 because latest is not a version: it cannot answer "which code is running" and a rollback has
nothing to go back to. kind load is needed because the kind node's containerd is not my Docker daemon: before
I ran it the pods sat in ErrImagePull and then ImagePullBackOff, with a repository-does-not-exist error.

## Why NodePort and not LoadBalancer

kind has no cloud provider, so type: LoadBalancer is accepted but EXTERNAL-IP stays `<pending>` forever with no error. NodePort opens fixed port 30080 on the node, which kind-cluster.yaml maps to 127.0.0.1:30080 on the
workstation.

## What scaling showed

week09-scaling.txt: 2/2 pods before and 4/4 after `kubectl scale --replicas=4`; the two original pods kept their age and two new ones appeared. Deleted pods were replaced by the ReplicaSet within seconds because the declared
state still said four; I set it back to 2.


## Why a GitHub-hosted runner cannot reach the cluster

A GitHub-hosted runner is a fresh virtual machine in GitHub's own network, handed one job and then destroyed. The kind API server listens on 127.0.0.1 inside a Docker container on my EC2 workstation. It has no public address, no DNS name, a security group in front of the machine, and no inbound path from GitHub's network. No token or secret fixes that, because nothing is being refused: there is nothing for the runner to connect to. This is network reachability, not permissions. `lab7-ci.yml` runs happily on ubuntu-latest because it only reads files in the repository. A self-hosted runner reverses the direction: the agent on the workstation polls GitHub outbound for jobs and runs them locally, next to Docker and the cluster.

## The self-hosted runner risk

A self-hosted runner executes the workflow from the triggering commit on my machine, as my user, with my instance profile and my kubeconfig in reach. On a public repository anyone can fork it, so a workflow triggered by a fork pull request would run a stranger's code on my workstation.

What I did about it:
- `lab7-deploy.yml` triggers on push to main only (plus `workflow_dispatch`) and has no `pull_request` trigger. Experiment 4 below confirms it.
- Settings > Actions > General: "Require approval for all external contributors".
- The deploy uses a scoped ServiceAccount (a namespaced Role) instead of cluster-admin.
- I deregister the runner at the end of the lab (removed, not just stopped).

Residual risk: anyone who can push to main (me, or anyone who takes my GitHub credentials) still gets arbitrary code execution on the workstation as ec2-user, with the LabRole instance profile and docker group membership, which is effectively root on that box. The mitigations shrink who can trigger the runner; they do not change what a trigger can do. The one control that would actually reduce it is an ephemeral runner, or a runner on a throwaway machine that is not also my workstation.

## What the ServiceAccount can and cannot do

The pipeline authenticates as `lab7-deployer`, bound by a namespaced Role to `lab7` only. From `week10-auth-can-i.txt`: patch deployments in lab7: yes; delete deployments in lab7: no; read secrets in lab7: no; create namespaces: no; delete nodes: no. It can write ConfigMaps because configuration is something a deploy legitimately changes. It cannot read Secrets because reading Secrets in a namespace means reading every credential in it. The pods still get APP_TOKEN because a `secretKeyRef` is resolved by the kubelet on the node under its own identity, not by whoever created the Deployment: being unable to read a Secret and being able to run a pod that uses one are different things.

## Why kubectl rollout status is its own step

`kubectl set image` returns success the moment the API server accepts the edit; it says nothing about whether a pod started. `rollout status` blocks until the new ReplicaSet is available or the timeout expires, and exits non-zero on timeout, so as its own step it fails the job. Without it, the deliberately broken deploy (`week10-deploy-red.txt`) would have reported a green run for an application whose new pods never became Ready.

## Rollback

I merged a PR that changed the readiness probe path to a path that does not exist. `lab7-deploy` ran on the push to main (run 46548569099) and failed at "Wait for the rollout" after the 120 s timeout: 0 of 2, then 1 of 2 new replicas updated, then `error: timed out waiting for the condition`. The new pod sat in CrashLoopBackOff (13 restarts), while the two old pods stayed `1/1 Running` and `/healthz` kept answering `ok`, so users never saw the failure.

A plain `kubectl rollout undo` went to the previous revision (7), which was an old `acs730-lab4:v1` ReplicaSet left over from Week 9, not the last good one. Its pod never became Ready and the status timed out. `rollout history` plus the ReplicaSet images showed the good one was revision 6 (`sha-c6efe4a9dcf9`), and `kubectl rollout undo --to-revision=6` finished with "successfully rolled out" (`week10-rollout-undo.txt`).

The undo only changed the cluster. `main` still contained the broken probe path, so the next push would have deployed it again and the cluster and Git would disagree. I fixed it with a commit through PR #28 (`lab7-fix-probe`), which redeployed green as `sha-b4e5bc3a2047` with two new Running pods.

## Experiments

Four experiments (two in Week 9, two in Week 10), each with a written prediction, what I ran, and what I saw.

### Experiment 1: Make the pull policy lie
 
**Prediction:** The image acs730-lab4:v1 is already in the node's image store, but I expected `imagePullPolicy: Always` to make the kubelet try to pull it from a registry anyway. Since there is no registry, I predicted the new pod would fail while the two existing pods kept serving.
 
**What I ran:** I patched the Deployment to `imagePullPolicy: Always`, waited 20 seconds, then ran `kubectl -n lab7 get pods` and `kubectl -n lab7 describe pod`. Then I ran `kubectl apply -f lab7/k8s/deployment.yaml` and `kubectl -n lab7 rollout status` to put it back.
 
**What I saw:** The rollout created a third pod, acs730-lab4-7f89d97794-xcbbm, which sat at 0/1 `ErrImagePull` and then `ImagePullBackOff`. The events said it failed to pull `docker.io/library/acs730-lab4:v1` with "pull access denied, repository does not exist". The two old pods stayed 1/1 Running the whole time, because the rolling update never got a Ready pod to replace them with. `Always` forces a registry pull on every container start no matter what is on the node, and no registry has my locally built image. Tagging the image `latest` would cause the same failure with nobody editing a policy line, because `latest` defaults to `Always`. Re-applying deployment.yaml restored `IfNotPresent` and the rollout finished successfully.
 
### Experiment 2: Change a ConfigMap and watch nothing happen
 
**Prediction:** I predicted the running pods would keep LOG_LEVEL=info after I applied the edited ConfigMap, and would only see debug after a restart.
 
**What I ran:** I changed LOG_LEVEL from "info" to "debug" in configmap.yaml, applied it, and ran `kubectl exec deploy/acs730-lab4 -- printenv LOG_LEVEL`. Then I ran `kubectl rollout restart` and printed it again. Afterwards I set it back to "info", applied it, restarted again, and ran `git diff --stat lab7/k8s/configmap.yaml`.
 
**What I saw:** Right after `configmap/acs730-lab4-config configured`, printenv still printed `info`. After `rollout restart` it printed `debug`. Values pulled in with `envFrom` are copied into the container's environment when the container starts, so editing the ConfigMap does not change pods that are already running. A deploy that only edits a ConfigMap can report success while changing nothing, which is why the Week 10 pipeline cannot just apply manifests and trust the result. After reverting and restarting, `git diff --stat` printed nothing, so the repository matches what I committed.

### Experiment 3 (Week 10, X.3): Shrink the Role until it breaks

**Prediction:** With the permission to patch deployments removed from the `lab7-deployer` Role, the pipeline would fail at the kubectl step with a Forbidden error, quickly, without ever reaching the rollout gate.

**What I ran:** I removed the patch permission from the Role, started `lab7-deploy` with `workflow_dispatch` on main, then read the failed log. I restored the Role and re-ran the deploy so main finished green.

**What I saw:** The run failed in 11 s (run 46519266542) with an error saying the ServiceAccount cannot patch deployments. After the Role was restored, the re-run went green in 12 s (run 46523471994). RBAC is enforced by the API server on every request, so a missing verb is a hard failure, and restoring the Role fixed it without touching the workflow.

### Experiment 4 (Week 10, X.4): Test the trigger, not the permissions

**Prediction:** A pull request from a branch would run only `lab7-ci`, because `lab7-deploy` has no `pull_request` trigger.

**What I ran:** I pushed a branch (`lab7-trigger-test`) with a trivial change, opened PR #26 and watched the runs with `gh run list`. I did not merge it; I closed it with `gh pr close 26 --delete-branch`.

**What I saw:** `lab7-ci/validate` passed on the PR, along with `lab3-ci` and `lab4-ci`. No `lab7-deploy` run appeared; its only entries were push and `workflow_dispatch` runs on main. The red `lab3-deploy` runs on PRs belong to the unrelated Lab 3 workflow. This is the control that matters most for a self-hosted runner: a PR can come from a fork, and if it triggered the deploy, a stranger's code would run on my workstation.
