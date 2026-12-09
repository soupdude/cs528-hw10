#!/bin/bash
# Shared settings for the HW10 scripts: read from the Terraform outputs.
# Sourced by the other scripts; run them from anywhere inside the repository.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF="$REPO/terraform"
RESULTS="$REPO/results"
mkdir -p "$RESULTS"

tfout() { terraform -chdir="$TF" output -raw "$1"; }
tfjson() { terraform -chdir="$TF" output -json "$1"; }

PROJECT=$(sed -n 's/^project_id *= *"\(.*\)".*/\1/p' "$TF/terraform.tfvars" 2>/dev/null || true)
PROJECT="${PROJECT:-$(gcloud config get-value project 2>/dev/null)}"
g() { gcloud --project="$PROJECT" --quiet "$@"; }

load_outputs() {
  LB_IP=$(tfout lb_ip)
  REGION=$(tfout region)
  BACKEND=$(tfout backend_service)
  LISTENER_VM=$(tfjson listener_vm | python3 -c 'import json,sys; print(json.load(sys.stdin)["name"])')
  LISTENER_ZONE=$(tfjson listener_vm | python3 -c 'import json,sys; print(json.load(sys.stdin)["zone"])')
  # "name zone" per line
  WEB_VMS=$(tfjson web_vms | python3 -c 'import json,sys; [print(k, v) for k, v in sorted(json.load(sys.stdin).items())]')
}

on_listener() { g compute ssh "$LISTENER_VM" --zone="$LISTENER_ZONE" --command="$1"; }
