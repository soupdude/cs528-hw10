#!/bin/bash
# Step 6: destroy everything Terraform created for HW10 (VMs and their boot disks,
# instance groups, load balancer, reserved IP, firewall rules, Cloud SQL instance,
# secret, Pub/Sub topic/subscription, code bucket, service accounts, IAM bindings),
# then show that no HW10 resources remain.
# The project, the HW2 bucket, HW4/5 resources and enabled APIs are not touched.
#   ./scripts/destroy.sh
source "$(dirname "$0")/common.sh"

echo "Save your results first: results/ holds the client, curl, database and failover output."
terraform -chdir="$TF" destroy
"$REPO/scripts/verify_cleanup.sh"
