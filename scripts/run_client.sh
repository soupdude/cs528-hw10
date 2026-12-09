#!/bin/bash
# Step 2: run the course http-client for 15 requests on the listener VM
# (a VM separate from the web servers), against the load balancer.
#   ./scripts/run_client.sh [num_requests=15] [seed=528]
source "$(dirname "$0")/common.sh"
load_outputs
N="${1:-15}"
SEED="${2:-528}"

echo "\$ hw10-client $N $SEED   # on $LISTENER_VM: http-client -d $LB_IP -p 80 -b '' -w 12k-files -n $N -i 11999 -r $SEED -t 5 -v"
on_listener "hw10-client $N $SEED" 2>&1 | tee "$RESULTS/http_client_output.txt"
