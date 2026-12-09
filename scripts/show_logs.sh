#!/bin/bash
# Step 3 (verification): the web servers' Cloud Logging entries (HW4 severities)
# and the Pub/Sub listener's output.
#   ./scripts/show_logs.sh [freshness=1h]
source "$(dirname "$0")/common.sh"
load_outputs
FRESH="${1:-1h}"

echo "== Cloud Logging: log hw10-web (WARNING 404, ERROR 501/500, CRITICAL forbidden)" \
  | tee "$RESULTS/cloud_logging.txt"
g logging read "logName=\"projects/$PROJECT/logs/hw10-web\"" --freshness="$FRESH" --limit=60 \
  --format='table(timestamp.date("%H:%M:%S"),severity,jsonPayload.message,jsonPayload.method,jsonPayload.file,jsonPayload.country,jsonPayload.zone)' \
  | tee -a "$RESULTS/cloud_logging.txt"

echo; echo "== Pub/Sub listener output on $LISTENER_VM (journalctl -u hw10-listener)" \
  | tee "$RESULTS/listener_output.txt"
on_listener "sudo journalctl -u hw10-listener --no-pager -o short-iso -n 40" 2>&1 \
  | tee -a "$RESULTS/listener_output.txt"
