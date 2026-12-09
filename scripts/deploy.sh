#!/bin/bash
# Step 1: create all HW10 infrastructure with Terraform, then wait until both
# web servers pass the load balancer's health check.
#   ./scripts/deploy.sh
source "$(dirname "$0")/common.sh"

if [ ! -f "$TF/terraform.tfvars" ]; then
  echo "Create terraform/terraform.tfvars first (copy terraform.tfvars.example)." >&2
  exit 1
fi
[ -f "$REPO/client/http-client" ] || echo "WARNING: client/http-client missing; hw10-client won't work on the listener VM."

terraform -chdir="$TF" init -upgrade
terraform -chdir="$TF" apply
terraform -chdir="$TF" output | tee "$RESULTS/terraform_outputs.txt"

"$REPO/scripts/check_health.sh"
