#!/bin/bash
# Wait (up to 15 minutes) until both web servers are HEALTHY behind the load
# balancer, then print the backend health. First boot takes ~3-6 minutes
# (apt, pip, then the server creates its tables before it starts serving).
#   ./scripts/check_health.sh
source "$(dirname "$0")/common.sh"
load_outputs

echo "Waiting for both backends of $BACKEND to be HEALTHY..."
deadline=$((SECONDS + 900))
while :; do
  states=$(g compute backend-services get-health "$BACKEND" --region="$REGION" \
             --format='value(status.healthStatus[].healthState)' | tr ';' '\n' | grep -cx HEALTHY || true)
  echo "  $(date +%H:%M:%S)  healthy backends: $states/2"
  [ "$states" -ge 2 ] && break
  if [ $SECONDS -gt $deadline ]; then
    echo "Timed out. Check a VM with:"
    echo "  gcloud compute ssh hw10-web-a --zone=<zone> --command='sudo journalctl -u google-startup-scripts -u hw10-web -n 80'"
    exit 1
  fi
  sleep 15
done

g compute backend-services get-health "$BACKEND" --region="$REGION" \
  --format='table(status.healthStatus[].instance.basename(),status.healthStatus[].healthState)' \
  | tee "$RESULTS/backend_health.txt"
echo "Load balancer: http://$LB_IP/12k-files/5.html"
