#!/usr/bin/env bash
set -euo pipefail

TALOS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TF_DIR="$(cd "$TALOS_DIR/terraform" && pwd)"
MODULE_DIR="$(cd "$TALOS_DIR/../terraform" && pwd)"
VARS_FILE="$TALOS_DIR/terraform/terraform.tfvars"
PLAN_FILE="$TF_DIR/talos.tfplan"
NETWORK_PLAN="$TF_DIR/network.tfplan"
DESTROY_PLAN="$TF_DIR/destroy.tfplan"
CONFIG_DIR="$(realpath -m "${TALOS_CONFIG_DIR:-$TALOS_DIR/.local/aws-userdata}")"
KUBERNETES_VERSION="${KUBERNETES_VERSION:-1.36.8}"
CNI="${TALOS_CNI:-cilium}"
CILIUM_DIR="$TALOS_DIR/../platform/cilium"
umask 077
AWS_REGION="${AWS_REGION:-ap-south-1}"
TALOS_VERSION="${TALOS_VERSION:-v1.14.8}"
TEST_INSTALLER="factory.talos.dev/aws-installer/376567988ad370138ad8b2698212367b8edcb69b5fd68c80be1f2ec7d603b4ba:$TALOS_VERSION"

tf() {
  terraform -chdir="$TF_DIR" "$@"
}

check_vars() {
  if [[ ! -f "$VARS_FILE" ]]; then
    echo "Create $VARS_FILE from terraform.tfvars.example first." >&2
    return 1
  fi
}

init_and_validate() {
  check_vars
  tf init
  terraform fmt "$VARS_FILE"
  for file in "$MODULE_DIR"/*.tf; do
    terraform fmt -check "$file"
  done
  tf fmt -check
  tf validate
}

# These are installation stages, not a scale-down or migration procedure.
no_deletions() {
  if ! tf show -json "$1" | jq -e '[.resource_changes[]? | select(.change.actions | index("delete"))] | length == 0' >/dev/null; then
    echo "Refusing installation plan containing deletes or replacements." >&2
    return 1
  fi
}

apply_plan() {
  check_vars
  no_deletions "$1"
  tf show "$1"
  read -r -p "Apply this saved plan and accept AWS charges? Type apply: " confirm
  [[ "$confirm" == "apply" ]] || { echo "Cancelled."; return 1; }
  tf apply "$1"
}

no_existing_nodes() {
  local state
  if state="$(tf state list 2>&1)"; then
    if grep -q 'aws_instance.node\[' <<<"$state"; then
      echo "Existing nodes found. Destroy using the original configuration or migrate state first." >&2
      return 1
    fi
  elif [[ "$state" != *"No state file was found"* ]]; then
    echo "$state" >&2
    return 1
  fi
}

# Use the selected state, and never treat an unreadable state as empty.
require_empty_state() {
  local state
  if ! state="$(tf state list)"; then
    echo "Cannot verify Terraform state. Refusing cleanup." >&2
    return 1
  fi
  if [[ -n "$state" ]]; then
    echo "Terraform still tracks resources. Refusing cleanup until destruction is complete." >&2
    return 1
  fi
}

destroy_cluster() {
  local state endpoint confirm
  check_vars
  echo "Terraform workspace:"
  tf workspace show
  state="$(tf state list)"
  if [[ -z "$state" ]]; then
    echo "No tracked resources in the selected state. No destroy performed."
    return 0
  fi
  if [[ -s "$CONFIG_DIR/api-endpoint" ]]; then
    if ! endpoint="$(api_endpoint)" || [[ "$(cat "$CONFIG_DIR/api-endpoint")" != "$endpoint" ]]; then
      echo "Selected configuration and Terraform API endpoint do not match. Verify the workspace and TALOS_CONFIG_DIR before destroying." >&2
      return 1
    fi
  fi
  tf plan -destroy -var=provision_nodes=false -out="$DESTROY_PLAN"
  chmod 600 "$DESTROY_PLAN"
  tf show "$DESTROY_PLAN"
  read -r -p "Destroy the selected cluster and its root disks? Type destroy: " confirm
  [[ "$confirm" == "destroy" ]] || { echo "Cancelled."; return 1; }
  tf apply "$DESTROY_PLAN"
  require_empty_state
  echo "Terraform state is empty. Verify AWS resources are gone before cleaning up local credentials."
}

cleanup_cluster() {
  local local_root confirm
  local_root="$(realpath -m "$TALOS_DIR/.local")"
  # Restrict automatic cleanup to generated configuration directories.
  if [[ "$CONFIG_DIR" != "$local_root/"* || "$CONFIG_DIR" == "$local_root" ]]; then
    echo "Refusing automatic cleanup outside $local_root. Review the custom configuration directory manually." >&2
    return 1
  fi
  require_empty_state
  echo "Terraform workspace:"
  tf workspace show
  echo "Configuration directory: $CONFIG_DIR"
  read -r -p "Confirm the selected cluster is destroyed and required backups are retained. Remove local generated files? Type cleanup: " confirm
  [[ "$confirm" == "cleanup" ]] || { echo "Cancelled."; return 1; }
  if [[ -d "$CONFIG_DIR" ]]; then
    rm -f -- "$CONFIG_DIR/"{time-server-patch.yaml,cni,secrets.yaml,controlplane.yaml,worker.yaml,talosconfig,api-endpoint,bootstrapped,kubeconfig,day2-upgrade}
    if ! rmdir -- "$CONFIG_DIR"; then
      echo "Configuration directory retained because it is not empty or cannot be removed. Preserve remaining files or choose a fresh configuration directory." >&2
      return 1
    fi
  fi
  rm -f -- "$NETWORK_PLAN" "$PLAN_FILE" "$DESTROY_PLAN"
  echo "Generated configuration and plans cleaned. Terraform state and tfvars retained."
  echo "Unset stale credentials in your shell: unset TALOSCONFIG KUBECONFIG"
}

api_endpoint() {
  tf output -raw kubernetes_api_endpoint
}

check_new_profile() {
  [[ "$TALOS_VERSION" == v1.14.8 && "$KUBERNETES_VERSION" == 1.36.8 ]] || {
    echo "This test branch is pinned to Talos v1.14.8 and Kubernetes v1.36.8. Use main for the current release." >&2
    return 1
  }
  case "$CNI" in
    cilium)
      [[ "$KUBERNETES_VERSION" =~ ^1\.36\.[0-9]+$ ]] || {
        echo "This Cilium profile requires Kubernetes 1.36.x. Select TALOS_CNI=flannel for a different version." >&2
        return 1
      }
      command -v helm >/dev/null || { echo "Missing Helm. Install Helm before creating a Cilium cluster." >&2; return 1; }
      [[ -s "$TALOS_DIR/patches/disable-flannel.yaml" && -s "$CILIUM_DIR/install.sh" && -s "$CILIUM_DIR/values.yaml" && -s "$TALOS_DIR/patches/cilium-values.yaml" ]] || {
        echo "Missing Cilium configuration files." >&2; return 1;
      }
      ;;
    flannel) ;;
    *) echo "TALOS_CNI must be cilium or flannel." >&2; return 1 ;;
  esac
}

# talosctl v1.15 can generate configuration and secrets for the older version.
generate_machine_configs() {
  local cluster="$1" endpoint="$2" dns="$3"
  shift 3
  talosctl gen secrets --talos-version "$TALOS_VERSION" -o secrets.yaml
  talosctl gen config "$cluster" "$endpoint" \
    --talos-version "$TALOS_VERSION" \
    --with-secrets secrets.yaml \
    --kubernetes-version "$KUBERNETES_VERSION" \
    --install-image "$TEST_INSTALLER" \
    --install-disk /dev/xvda \
    --additional-sans "$dns" \
    --config-patch @time-server-patch.yaml \
    "$@" \
    --with-docs=false \
    --with-examples=false
}

# Use the saved profile, not the current shell default.
saved_cni() {
  local selected
  if [[ -s "$CONFIG_DIR/cni" ]]; then
    selected="$(cat "$CONFIG_DIR/cni")"
  elif grep -q '^kind: KubeFlannelCNIConfig$' "$CONFIG_DIR/controlplane.yaml"; then
    selected=flannel
  else
    echo "Missing CNI profile for a configuration without Flannel. Inspect the original configuration before continuing." >&2
    return 1
  fi
  case "$selected" in
    cilium)
      if grep -q '^kind: KubeFlannelCNIConfig$' "$CONFIG_DIR/controlplane.yaml"; then
        echo "Cilium profile conflicts with the generated Flannel configuration." >&2
        return 1
      fi
      ;;
    flannel)
      if ! grep -q '^kind: KubeFlannelCNIConfig$' "$CONFIG_DIR/controlplane.yaml"; then
        echo "Flannel profile conflicts with the generated configuration." >&2
        return 1
      fi
      ;;
    *) echo "Unknown saved CNI profile." >&2; return 1 ;;
  esac
  printf '%s\n' "$selected"
}

check_configs() {
  local file endpoint
  for file in controlplane.yaml worker.yaml talosconfig api-endpoint; do
    [[ -s "$CONFIG_DIR/$file" ]] || { echo "Missing or empty $CONFIG_DIR/$file. Complete Step 1 with the same TALOS_CONFIG_DIR before continuing." >&2; return 1; }
  done
  if ! endpoint="$(api_endpoint)" || [[ -z "$endpoint" ]]; then
    echo "Terraform API endpoint is missing. Complete network provisioning first." >&2
    return 1
  fi
  [[ "$(cat "$CONFIG_DIR/api-endpoint")" == "$endpoint" ]] || {
    echo "Machine configuration is for a different API endpoint. Select the matching Terraform state and TALOS_CONFIG_DIR." >&2
    return 1
  }
  for file in controlplane.yaml worker.yaml; do
    talosctl validate --config "$CONFIG_DIR/$file" --mode cloud
    if (( $(wc -c < "$CONFIG_DIR/$file") > 16384 )); then
      echo "$file exceeds the EC2 user-data limit." >&2
      return 1
    fi
  done
}

control_plane_addresses() {
  local nodes
  if ! nodes="$(tf output -json nodes)" ||
     ! public_ip="$(jq -er '."control-plane-1".public_ip | strings | select(length > 0)' <<<"$nodes")" ||
     ! private_ip="$(jq -er '."control-plane-1".private_ip | strings | select(length > 0)' <<<"$nodes")"; then
    echo "Terraform state has no control-plane-1 with both public and private IPs. Complete Step 1 before bootstrap." >&2
    return 1
  fi
}

# Fail once for missing local inputs or state outputs before retrying readiness.
check_provisioned() {
  local tool
  for tool in terraform jq talosctl kubectl; do
    command -v "$tool" >/dev/null || {
      echo "Missing required tool: $tool. Complete the prerequisites first." >&2
      return 1
    }
  done
  check_configs
  control_plane_addresses
  selected_cni="$(saved_cni)"
  if [[ "$selected_cni" == cilium ]]; then
    command -v helm >/dev/null || { echo "Missing Helm. Install Helm before bootstrap." >&2; return 1; }
    [[ -s "$CILIUM_DIR/install.sh" && -s "$CILIUM_DIR/values.yaml" && -s "$TALOS_DIR/patches/cilium-values.yaml" ]] || {
      echo "Missing Cilium Helm values." >&2; return 1;
    }
  fi
  talosctl --talosconfig "$CONFIG_DIR/talosconfig" config info >/dev/null
  expected_nodes="$(expected_node_ips)"
}

configure_client() {
  check_configs
  control_plane_addresses
  export TALOSCONFIG="$CONFIG_DIR/talosconfig"
  talosctl config endpoint "$public_ip"
  talosctl config node "$private_ip"
}

# Compose the original stages without bypassing their plan and bootstrap prompts.
run_stage() {
  bash "$TALOS_DIR/install.sh" "$1"
}

# Retry readiness checks only, never the mutating etcd bootstrap command.
wait_stage() {
  local stage="$1" attempt
  for attempt in {1..18}; do
    if run_stage "$stage"; then
      return 0
    fi
    if (( attempt < 18 )); then
      echo "$stage not ready; retrying in 10 seconds."
      sleep 10
    fi
  done
  echo "$stage failed after 18 attempts. Check cluster health before retrying." >&2
  return 1
}

# Use the Terraform inventory, not a fixed node count or just API readiness.
expected_node_ips() {
  local expected
  if ! expected="$(tf output -json nodes | jq -ce 'to_entries | map(.value.private_ip) | select(length > 0 and all(.[]; type == "string" and length > 0) and (length == (unique | length)))')"; then
    echo "Cannot determine expected node private IPs from Terraform state." >&2
    return 1
  fi
  printf '%s\n' "$expected"
}

wait_expected_nodes() {
  local expected="$1" total nodes ready missing remaining attempt
  total="$(jq 'length' <<<"$expected")"
  for attempt in {1..60}; do
    if nodes="$(kubectl --kubeconfig "$CONFIG_DIR/kubeconfig" --request-timeout=10s get nodes -o json)" &&
       ready="$(jq -ce '[.items[] | select(any(.status.conditions[]?; .type == "Ready" and .status == "True")) | .status.addresses[]? | select(.type == "InternalIP") | .address] | unique' <<<"$nodes")" &&
       missing="$(jq -cn --argjson expected "$expected" --argjson ready "$ready" '$expected - $ready')"; then
      remaining="$(jq 'length' <<<"$missing")"
      echo "Expected nodes Ready: $((total - remaining))/$total"
      if (( remaining == 0 )); then
        return 0
      fi
    else
      echo "Cannot retrieve node readiness; retrying."
    fi
    if (( attempt < 60 )); then
      sleep 10
    fi
  done
  echo "Not all expected nodes became Ready after 60 checks. Inspect node status, then rerun make bootstrap with the same configuration." >&2
  kubectl --kubeconfig "$CONFIG_DIR/kubeconfig" --request-timeout=10s get nodes -o wide || true
  return 1
}

if [[ "${BASH_SOURCE[0]}" != "$0" ]]; then return; fi

case "${1:-check}" in
  provision)
    check_vars
    [[ ! -e "$CONFIG_DIR" ]] || {
      echo "Configuration directory already exists: $CONFIG_DIR. Resume the appropriate individual stage or use a new directory for a fresh cluster." >&2
      exit 1
    }
    for stage in check network-plan network-apply config plan apply; do
      run_stage "$stage"
    done
    check_provisioned
    run_stage output
    ;;
  bootstrap-cluster)
    check_provisioned
    wait_stage verify
    if [[ -e "$CONFIG_DIR/bootstrapped" ]]; then
      echo "Bootstrap already completed; checking Kubernetes access."
    else
      run_stage bootstrap
      echo "Waiting 30 seconds for etcd and the Kubernetes API to start..."
      sleep 30
    fi
    wait_stage kubeconfig
    if [[ "$selected_cni" == cilium ]]; then
      bash "$CILIUM_DIR/install.sh" install "$CONFIG_DIR/kubeconfig" "$TALOS_DIR/patches/cilium-values.yaml" "$(jq -er 'length' <<<"$expected_nodes")"
    fi
    wait_expected_nodes "$expected_nodes"
    if [[ "$selected_cni" == cilium ]]; then
      bash "$CILIUM_DIR/install.sh" verify "$CONFIG_DIR/kubeconfig"
    fi
    kubectl --kubeconfig "$CONFIG_DIR/kubeconfig" --request-timeout=15s get nodes -o wide
    kubectl --kubeconfig "$CONFIG_DIR/kubeconfig" --request-timeout=15s get pods -A
    ;;
  destroy)
    destroy_cluster
    ;;
  cleanup)
    cleanup_cluster
    ;;
  check)
    check_new_profile
    if [[ "$CNI" == cilium ]]; then helm version --short; fi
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
  network-plan)
    init_and_validate
    no_existing_nodes
    tf plan -var=provision_nodes=false -out="$NETWORK_PLAN"
    chmod 600 "$NETWORK_PLAN"
    no_deletions "$NETWORK_PLAN"
    ;;
  network-apply)
    apply_plan "$NETWORK_PLAN"
    api_endpoint
    echo
    ;;
  config)
    check_new_profile
    no_existing_nodes
    endpoint="$(api_endpoint)"
    cluster="$(tf output -raw cluster_name)"
    dns="${endpoint#https://}"
    dns="${dns%:6443}"
    [[ ! -e "$CONFIG_DIR" ]] || {
      echo "Configuration directory already exists: $CONFIG_DIR. Set TALOS_CONFIG_DIR to a new path for a new cluster." >&2
      exit 1
    }
    mkdir -p "$CONFIG_DIR"
    chmod 700 "$CONFIG_DIR"
    (
      cd "$CONFIG_DIR"
      cat > time-server-patch.yaml <<'EOF'
apiVersion: v1alpha1
kind: TimeSyncConfig
ntp:
  servers:
    - 169.254.169.123
EOF
      cni_patch=()
      if [[ "$CNI" == cilium ]]; then
        cni_patch=(--config-patch-control-plane "@$TALOS_DIR/patches/disable-flannel.yaml")
      fi
      generate_machine_configs "$cluster" "$endpoint" "$dns" "${cni_patch[@]}"
      printf '%s\n' "$endpoint" > api-endpoint
      printf '%s\n' "$CNI" > cni
      chmod 600 secrets.yaml controlplane.yaml worker.yaml talosconfig api-endpoint
    )
    check_configs
    saved_cni >/dev/null
    echo "Validated machine configurations in $CONFIG_DIR"
    ;;
  plan)
    init_and_validate
    check_configs
    tf plan -var=provision_nodes=true -var="machine_config_dir=$CONFIG_DIR" -out="$PLAN_FILE"
    chmod 600 "$PLAN_FILE"
    no_deletions "$PLAN_FILE"
    ;;
  show)
    tf show "$PLAN_FILE"
    ;;
  apply)
    apply_plan "$PLAN_FILE"
    ;;
  output)
    tf output -json nodes | jq
    api_endpoint
    echo
    ;;
  verify)
    configure_client
    talosctl version
    talosctl services
    ;;
  bootstrap)
    configure_client
    [[ ! -e "$CONFIG_DIR/bootstrapped" ]] || { echo "Bootstrap already completed for this configuration." >&2; exit 1; }
    read -r -p "Bootstrap etcd once for this fresh cluster? Type bootstrap: " confirm
    [[ "$confirm" == "bootstrap" ]] || { echo "Cancelled."; exit 1; }
    talosctl bootstrap
    touch "$CONFIG_DIR/bootstrapped"
    ;;
  kubeconfig)
    configure_client
    endpoint="$(api_endpoint)"
    dns="${endpoint#https://}"
    dns="${dns%:6443}"
    # Generate and verify a fresh kubeconfig before replacing the previous local file.
    kube_dir="$(mktemp -d "$CONFIG_DIR/.kubeconfig-XXXXXX")"
    trap 'rm -f "$kube_dir/kubeconfig"; rmdir "$kube_dir"' EXIT
    talosctl kubeconfig "$kube_dir/kubeconfig" --merge=false
    cluster="$(kubectl --kubeconfig "$kube_dir/kubeconfig" config view --minify -o jsonpath='{.clusters[0].name}')"
    kubectl --kubeconfig "$kube_dir/kubeconfig" config set-cluster "$cluster" \
      --server="https://$public_ip:6443" --tls-server-name="$dns"
    kubectl --kubeconfig "$kube_dir/kubeconfig" --request-timeout=15s get --raw='/readyz'
    echo
    chmod 600 "$kube_dir/kubeconfig"
    mv -f "$kube_dir/kubeconfig" "$CONFIG_DIR/kubeconfig"
    echo "Use: export KUBECONFIG=$CONFIG_DIR/kubeconfig"
    ;;
  *)
    echo "Usage: bash talos/install.sh [provision|bootstrap-cluster|destroy|cleanup|check|ami|network-plan|network-apply|config|plan|show|apply|output|verify|bootstrap|kubeconfig]" >&2
    exit 2
    ;;
esac
