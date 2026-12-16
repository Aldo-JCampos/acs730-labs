#!/usr/bin/env bash
# Builds ~/.kube/final-deployer.conf: a kubeconfig that authenticates as the
# final-deployer ServiceAccount (namespaced Role), not as the kind cluster admin.
# Run from anywhere. Re-run it to refresh the 24 h token (e.g. at a cold start).
set -euo pipefail

CONF="$HOME/.kube/final-deployer.conf"
CTX="kind-acs730"
NS="final-project"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

kubectl config use-context "$CTX" >/dev/null
kubectl apply -f final-project/k8s/namespace.yaml
kubectl apply -f final-project/k8s/rbac.yaml

TOKEN="$(kubectl -n "$NS" create token final-deployer --duration=24h)"

mkdir -p "$HOME/.kube"
kubectl config view --minify --raw > "$CONF"
chmod 600 "$CONF"

KUBECONFIG="$CONF" kubectl config unset users >/dev/null
KUBECONFIG="$CONF" kubectl config set-credentials final-deployer --token="$TOKEN" >/dev/null
KUBECONFIG="$CONF" kubectl config set-context --current \
  --user=final-deployer --namespace="$NS" >/dev/null

# "kubectl auth can-i" exits 1 on "no"; || true lets all answers print.
echo "==> $CONF authenticates as final-deployer in $NS"
echo -n "can patch deployments in $NS:  "; KUBECONFIG="$CONF" kubectl auth can-i patch deployments -n "$NS" || true
echo -n "can delete deployments in $NS: "; KUBECONFIG="$CONF" kubectl auth can-i delete deployments -n "$NS" || true
echo -n "can read secrets in $NS:       "; KUBECONFIG="$CONF" kubectl auth can-i get secrets -n "$NS" || true
echo -n "can create namespaces:         "; KUBECONFIG="$CONF" kubectl auth can-i create namespaces || true
echo -n "can delete nodes:              "; KUBECONFIG="$CONF" kubectl auth can-i delete nodes || true
