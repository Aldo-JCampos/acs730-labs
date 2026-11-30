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

## Experiments

Two experiments, each with a written prediction, what I ran, and what I saw.
 
### Experiment 1: Make the pull policy lie
 
**Prediction:** The image acs730-lab4:v1 is already in the node's image store, but I expected `imagePullPolicy: Always` to make the kubelet try to pull it from a registry anyway. Since there is no registry, I predicted the new pod would fail while the two existing pods kept serving.
 
**What I ran:** I patched the Deployment to `imagePullPolicy: Always`, waited 20 seconds, then ran `kubectl -n lab7 get pods` and `kubectl -n lab7 describe pod`. Then I ran `kubectl apply -f lab7/k8s/deployment.yaml` and `kubectl -n lab7 rollout status` to put it back.
 
**What I saw:** The rollout created a third pod, acs730-lab4-7f89d97794-xcbbm, which sat at 0/1 `ErrImagePull` and then `ImagePullBackOff`. The events said it failed to pull `docker.io/library/acs730-lab4:v1` with "pull access denied, repository does not exist". The two old pods stayed 1/1 Running the whole time, because the rolling update never got a Ready pod to replace them with. `Always` forces a registry pull on every container start no matter what is on the node, and no registry has my locally built image. Tagging the image `latest` would cause the same failure with nobody editing a policy line, because `latest` defaults to `Always`. Re-applying deployment.yaml restored `IfNotPresent` and the rollout finished successfully.
 
### Experiment 2: Change a ConfigMap and watch nothing happen
 
**Prediction:** I predicted the running pods would keep LOG_LEVEL=info after I applied the edited ConfigMap, and would only see debug after a restart.
 
**What I ran:** I changed LOG_LEVEL from "info" to "debug" in configmap.yaml, applied it, and ran `kubectl exec deploy/acs730-lab4 -- printenv LOG_LEVEL`. Then I ran `kubectl rollout restart` and printed it again. Afterwards I set it back to "info", applied it, restarted again, and ran `git diff --stat lab7/k8s/configmap.yaml`.
 
**What I saw:** Right after `configmap/acs730-lab4-config configured`, printenv still printed `info`. After `rollout restart` it printed `debug`. Values pulled in with `envFrom` are copied into the container's environment when the container starts, so editing the ConfigMap does not change pods that are already running. A deploy that only edits a ConfigMap can report success while changing nothing, which is why the Week 10 pipeline cannot just apply manifests and trust the result. After reverting and restarting, `git diff --stat` printed nothing, so the repository matches what I committed.

<!-- trigger test -->
