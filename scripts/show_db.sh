#!/bin/bash
# Step 4: print both database tables (requests and failed_requests) from the
# listener VM and save them to results/. Health probes are never stored.
#   ./scripts/show_db.sh [--last N]      (default: every row)
source "$(dirname "$0")/common.sh"
load_outputs
NAME="db_tables_$(date +%H%M%S).txt"
on_listener "sudo hw10-show-db $*" 2>&1 | tee "$RESULTS/$NAME"
echo "Saved to results/$NAME"
