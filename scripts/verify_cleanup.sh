#!/bin/bash
# Show that no HW10 resources remain, that earlier homework resources are still
# there, and that the reused HW5 SQL instance (if any) is stopped.
#   ./scripts/verify_cleanup.sh
source "$(dirname "$0")/common.sh"
OUT="$RESULTS/cleanup_check.txt"
: > "$OUT"
left=0

check() {  # check <label> <gcloud args...>; lists anything whose name contains hw10
  local found
  found=$(g "$@" --format='value(name)' 2>/dev/null | grep -i hw10 || true)
  if [ -n "$found" ]; then
    left=1; printf '  %-26s STILL PRESENT: %s\n' "$1" "$(echo $found)"
  else
    printf '  %-26s none\n' "$1"
  fi
}

{
echo "== HW10 resources (anything named *hw10*) in $PROJECT"
check "VM instances"            compute instances list
check "disks"                   compute disks list
check "reserved IP addresses"   compute addresses list
check "forwarding rules"        compute forwarding-rules list
check "backend services"        compute backend-services list
check "health checks"           compute health-checks list
check "instance groups"         compute instance-groups list
check "firewall rules"          compute firewall-rules list
check "Cloud SQL instances"     sql instances list
check "Pub/Sub topics"          pubsub topics list
check "Pub/Sub subscriptions"   pubsub subscriptions list
check "secrets"                 secrets list
check "service accounts"        iam service-accounts list
found=$(g storage buckets list --format='value(name)' 2>/dev/null | grep -i hw10 || true)
printf '  %-26s %s\n' "buckets" "${found:-none}"; [ -n "$found" ] && left=1

echo
echo "== Earlier homework resources (kept)"
g storage buckets list --format='value(name)' | sed 's/^/  bucket: /'
g sql instances list --format='table(name,state,settings.activationPolicy)' | sed 's/^/  /'
g pubsub topics list --format='value(name.basename())' | sed 's/^/  topic: /'
echo
if [ "$left" = 0 ]; then echo "RESULT: no HW10 resources remain."; else echo "RESULT: some HW10 resources remain (see above)."; fi
echo "Reused SQL instances should show activationPolicy NEVER (stopped). To stop one:"
echo "  gcloud sql instances patch hw5-db --activation-policy=NEVER"
} 2>&1 | tee "$OUT"
