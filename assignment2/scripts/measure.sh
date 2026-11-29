#!/usr/bin/env bash
# measure.sh <label> <Lab-tag-value>
#
# CLOCK POSITIONS (identical for both measurements):
#   t0 = the instance's LaunchTime, as EC2 itself reports it
#   t1 = the first moment curl to http://<public-ip>/ returns HTTP 200
#
# Waits for a matching instance to appear, so you can start it BEFORE
# the instance exists. No instance id or IP is printed (they are not
# evidence, and they must not end up in the repo).
set -euo pipefail

label=${1:?usage: measure.sh <label> <Lab-tag-value>}
lab=${2:?usage: measure.sh <label> <Lab-tag-value>}

echo "== ${label} =="
echo "t0 (start) = LaunchTime of the instance, as reported by EC2"
echo "t1 (end)   = first HTTP 200 from http://<public-ip>/"

ip=""; launch=""
while [ -z "$ip" ] || [ "$ip" = "None" ]; do
  out=$(aws ec2 describe-instances \
    --filters "Name=tag:Lab,Values=${lab}" "Name=instance-state-name,Values=pending,running" \
    --query 'sort_by(Reservations[].Instances[], &LaunchTime)[0].[PublicIpAddress,LaunchTime]' \
    --output text 2>/dev/null || true)
  ip=$(echo "$out" | awk '{print $1}')
  launch=$(echo "$out" | awk '{print $2}')
  [ -z "$ip" ] || [ "$ip" = "None" ] && sleep 2
done

t0=$(date -u -d "$launch" +%s)
echo "t0 = ${launch}"

until [ "$(curl -s -o /dev/null -m 2 -w '%{http_code}' "http://${ip}/" || true)" = "200" ]; do
  sleep 1
done

t1=$(date +%s)
echo "t1 = $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "${label}: $(( t1 - t0 )) seconds"
