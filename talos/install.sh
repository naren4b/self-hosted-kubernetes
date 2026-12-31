#!/usr/bin/env bash
set -euo pipefail

TALOS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TF_DIR="$(cd "$TALOS_DIR/../terraform" && pwd)"
VARS_FILE="$TALOS_DIR/terraform/terraform.tfvars"
PLAN_FILE="$TALOS_DIR/terraform/talos.tfplan"
AWS_REGION="${AWS_REGION:-ap-south-1}"
TALOS_VERSION="${TALOS_VERSION:-v1.15.0}"

tf() {
  terraform -chdir="$TF_DIR" "$@"
}

# Avoid mixing deployment profiles in the shared Terraform root.
check_vars() {
  local file
  for file in "$TF_DIR/terraform.tfvars" "$TF_DIR/terraform.tfvars.json" \
              "$TF_DIR/"*.auto.tfvars "$TF_DIR/"*.auto.tfvars.json; do
    if [[ -f "$file" ]]; then
      echo "Move the root variable file out of the shared directory: $file" >&2
      return 1
    fi
  done
  if [[ ! -f "$VARS_FILE" ]]; then
    echo "Create $VARS_FILE from terraform.tfvars.example first." >&2
    return 1
  fi
}

case "${1:-check}" in
  check)
    curl --version
    jq --version
    aws --version
    terraform version
    talosctl version --client
    kubectl version --client
    aws sts get-caller-identity
    ;;
  ami)
    aws ec2 describe-images \
      --region "$AWS_REGION" \
      --owners 540036508848 \
      --filters \
        "Name=name,Values=talos-$TALOS_VERSION-$AWS_REGION-amd64" \
        "Name=architecture,Values=x86_64" \
        "Name=state,Values=available" \
      --query 'Images[].{AMI:ImageId,Name:Name,Architecture:Architecture,RootDevice:RootDeviceName}' \
      --output table
    ;;
  plan)
    check_vars
    tf init
    terraform fmt "$VARS_FILE"
    tf fmt -check
    tf validate
    tf plan -var-file="$VARS_FILE" -out="$PLAN_FILE"
    ;;
  show)
    tf show "$PLAN_FILE"
    ;;
  apply)
    check_vars
    tf show "$PLAN_FILE"
    read -r -p "Apply this saved plan and accept AWS charges? Type apply: " confirm
    [[ "$confirm" == "apply" ]] || { echo "Cancelled."; exit 1; }
    tf apply "$PLAN_FILE"
    ;;
  output)
    tf output -json nodes | jq
    tf output -raw kubernetes_api_endpoint
    echo
    ;;
  verify)
    public_ip="$(tf output -json nodes | jq -er '."control-plane-1".public_ip | select(length > 0)')"
    # Read-only check of a fresh node in maintenance mode.
    talosctl version --insecure --nodes "$public_ip"
    ;;
  *)
    echo "Usage: bash talos/install.sh [check|ami|plan|show|apply|output|verify]" >&2
    exit 2
    ;;
esac
