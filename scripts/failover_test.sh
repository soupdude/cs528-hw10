#!/bin/bash
# Step 5: failover test (HW8 target: under one minute).
#   1. client sends a request every 0.5 s (new connection each, 2 s timeout) and
#      prints the zone that answered; both backends should appear
#   2. after WARMUP seconds the web VM in the first zone is STOPPED
#   3. the client keeps going for AFTER seconds; the analysis reports errors/timeouts,
#      the failover time and the surviving backend's responses
#   RESTART=1 also starts the VM again afterwards and records the recovery (optional).
#
#   ./scripts/failover_test.sh            (WARMUP=30 AFTER=90 by default)
#   RESTART=1 ./scripts/failover_test.sh
source "$(dirname "$0")/common.sh"
load_outputs
WARMUP="${WARMUP:-30}"
AFTER="${AFTER:-90}"
read -r VM ZONE <<<"$(echo "$WEB_VMS" | head -n1)"
CSV="$RESULTS/failover.csv"
LOG="$RESULTS/failover_client.txt"
REPORT="$RESULTS/failover_report.txt"

echo "Backends before the test:"
g compute backend-services get-health "$BACKEND" --region="$REGION" \
  --format='table(status.healthStatus[].instance.basename(),status.healthStatus[].healthState)'

python3 "$REPO/scripts/lb_client.py" run --url "http://$LB_IP" --interval 0.5 --timeout 2 \
  --duration $((WARMUP + AFTER)) --csv "$CSV" > "$LOG" 2>&1 &
CLIENT=$!
trap 'kill $CLIENT 2>/dev/null || true' EXIT
tail -f "$LOG" --pid=$CLIENT &

sleep "$WARMUP"
T0=$(python3 -c 'import time; print(f"{time.time():.3f}")')
echo ">>> $(date +%H:%M:%S.%3N) stopping $VM in $ZONE" | tee "$RESULTS/failover_stop.txt"
g compute instances stop "$VM" --zone="$ZONE" --async >/dev/null
echo "stop_epoch=$T0 vm=$VM zone=$ZONE" >> "$RESULTS/failover_stop.txt"

wait $CLIENT || true
sleep 1
echo; echo "================ FAILOVER REPORT ================" | tee "$REPORT"
python3 "$REPO/scripts/lb_client.py" analyze --csv "$CSV" --stop-time "$T0" \
  --stopped-zone "$ZONE" | tee -a "$REPORT"
g compute backend-services get-health "$BACKEND" --region="$REGION" \
  --format='table(status.healthStatus[].instance.basename(),status.healthStatus[].healthState)' \
  | tee -a "$REPORT"

if [ "${RESTART:-0}" = 1 ]; then
  echo; echo ">>> $(date +%H:%M:%S) starting $VM again (recovery test)" | tee -a "$REPORT"
  g compute instances start "$VM" --zone="$ZONE" --async >/dev/null
  python3 "$REPO/scripts/lb_client.py" run --url "http://$LB_IP" --interval 1 --timeout 2 \
    --duration 240 --csv "$RESULTS/recovery.csv" | tee "$RESULTS/recovery_client.txt"
  first=$(awk -F, -v z="$ZONE" 'NR>1 && $5==z {print $2; exit}' "$RESULTS/recovery.csv")
  echo "First response from $ZONE after restart: ${first:-not within 4 minutes}" | tee -a "$REPORT"
fi
echo "Saved: results/failover_client.txt, failover.csv, failover_report.txt"
