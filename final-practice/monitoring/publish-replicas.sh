#!/usr/bin/env bash
set -euo pipefail
export KUBECONFIG="${KUBECONFIG:-/home/ec2-user/.kube/config}"

available=$(kubectl -n acs730-final get deployment acs730-web -o jsonpath='{.status.availableReplicas}' 2>/dev/null || true)

aws cloudwatch put-metric-data --region us-east-1 \
  --namespace ACS730/Final --metric-name AvailableReplicas \
  --dimensions Deployment=acs730-web --unit Count --value "${available:-0}"
