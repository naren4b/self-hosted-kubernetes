#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/install.sh"

fail() { echo "$*" >&2; exit 1; }
confirm() {
  local answer
  read -r -p "$1 Type $2: " answer
  [[ "$answer" == "$2" ]] || fail "Cancelled."
}
kube() { kubectl --kubeconfig "$CONFIG_DIR/kubeconfig" "$@"; }
talos() { talosctl --talosconfig "$CONFIG_DIR/talosconfig" --endpoints "$public_ip" "$@"; }

check_cluster() {
  check_provisioned
  [[ -f "$CONFIG_DIR/bootstrapped" ]] || fail "Missing bootstrap marker. Verify the existing cluster first."
  dns="$(api_endpoint)"
  dns="${dns#https://}"
  dns="${dns%:6443}"
  talos -n "$private_ip" version >/dev/null
}

check_client() {
  [[ -s "$CONFIG_DIR/kubeconfig" ]] || fail "Missing kubeconfig. Run make renew-kubeconfig."
  kube config view --minify -o json | jq -e \
    --arg server "https://$public_ip:6443" --arg dns "$dns" \
    '.clusters | length == 1 and .[0].cluster.server == $server and .[0].cluster["tls-server-name"] == $dns and .[0].cluster["insecure-skip-tls-verify"] != true' >/dev/null \
    || fail "Kubeconfig does not match the selected cluster or TLS settings."
}

# Match every registered node to Terraform by private IP, role and readiness.
check_nodes() {
  inventory="$(tf output -json nodes)"
  live="$(kube --request-timeout=15s get nodes -o json)"
  jq -e --argjson inventory "$inventory" '
    .items as $nodes |
    ($nodes | length) == ($inventory | length) and
    all($inventory[]; . as $machine |
      [$nodes[] | select(any(.status.addresses[]?; .type == "InternalIP" and .address == $machine.private_ip))] |
      length == 1 and
      all(.[]; (.metadata.labels | has("node-role.kubernetes.io/control-plane")) == ($machine.role == "control-plane") and
        .spec.unschedulable != true and any(.status.conditions[]?; .type == "Ready" and .status == "True")))
  ' <<<"$live" >/dev/null || fail "Node inventory, roles or readiness do not match. Inspect the cluster before continuing."
}

check_health() {
  check_client
  kube --request-timeout=15s get --raw=/readyz || fail "Kubernetes API is not ready."
  echo
  check_nodes
  local cp workers
  cp="$(jq -er '[.[] | select(.role == "control-plane") | .private_ip] | join(",") | select(length > 0)' <<<"$inventory")"
  workers="$(jq -r '[.[] | select(.role == "worker") | .private_ip] | join(",")' <<<"$inventory")"
  local args=(--control-plane-nodes "$cp")
  if [[ -n "$workers" ]]; then args+=(--worker-nodes "$workers"); fi
  # Run on the control plane and avoid NLB self-connections. Talos includes 127.0.0.1 in the API certificate SANs.
  talos -n "$private_ip" health --server=true --k8s-endpoint=https://127.0.0.1:6443 "${args[@]}" --wait-timeout=3m \
    || fail "Talos cluster health check failed. Inspect the cluster before continuing."
  if [[ "$selected_cni" == cilium ]]; then
    bash "$CILIUM_DIR/install.sh" verify "$CONFIG_DIR/kubeconfig"
  fi
}

node_for_ip() {
  jq -ce --arg ip "$1" '[.items[] | select(any(.status.addresses[]?; .type == "InternalIP" and .address == $ip))] | select(length == 1) | .[0]' <<<"$live"
}

# Distinguish refreshed EC2 state from actions the saved plan will apply.
# Review observed updates, but block drift that changes node identity or security.
worker_change() {
  jq -ce '
    def summary:
      .change as $c |
      {address, actions:$c.actions,
       fields: ((($c.before // {}) + ($c.after // {})) | keys |
                map(. as $field | select($c.before[$field] != $c.after[$field])))};
    def root_disk:
      [(.root_block_device // [])[] | {volume_id, volume_type, volume_size, encrypted, kms_key_id, delete_on_termination}];
    def stable_node_refresh:
      .mode == "managed" and
      (.address | test("^module[.]infrastructure[.]aws_instance[.]node\\[\"(control-plane|worker)-[1-9][0-9]*\"\\]$")) and
      .change.actions == ["update"] and
      (.change as $c |
        ($c.before.id | type == "string" and length > 0) and
        ($c.before.private_ip | type == "string" and length > 0) and
        all(["id", "private_ip", "public_ip", "ami", "instance_type", "subnet_id",
             "vpc_security_group_ids", "iam_instance_profile", "key_name", "user_data",
             "user_data_replace_on_change", "associate_public_ip_address", "metadata_options"][];
            . as $key | $c.before[$key] == $c.after[$key]) and
        ($c.before | root_disk) == ($c.after | root_disk));
    [.resource_drift[]? | select(.change.actions != ["no-op"])] as $drift |
    if any($drift[]; stable_node_refresh | not)
      then error("Unexpected state drift; inspect before continuing: \($drift | map(summary))")
      else . end |
    [.resource_changes[]? | select(.mode == "managed" and .change.actions != ["no-op"])] |
    (if length == 0 then {action:"none"}
    elif length == 1 and
      (.[0].address | test("^module[.]infrastructure[.]aws_instance[.]node\\[\"worker-[1-9][0-9]*\"\\]$")) and
      (.[0].change.actions == ["create"] or .[0].change.actions == ["delete"])
    then .[0] | {action:.change.actions[0], key:(.address | capture("\\[\"(?<key>worker-[0-9]+)\"\\]$").key), id:.change.before.id, ip:.change.before.private_ip}
    else error("Only one worker create or delete is allowed; no other managed changes or replacements")
    end) + {observed_drift:($drift | map(summary))}'
}

check_launch_profile() {
  [[ ! -e "$CONFIG_DIR/day2-upgrade" ]] || fail "An upgrade changed the live cluster. Align the launch AMI and machine configs using a reviewed migration before adding workers."
  # Check the original Kubernetes image in the generated worker config.
  local version
  version="$(sed -nE 's/^[[:space:]]*image:.*\/kubelet:(v[0-9]+\.[0-9]+\.[0-9]+)[[:space:]]*$/\1/p' "$CONFIG_DIR/worker.yaml" | sort -u)"
  [[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Cannot identify the original kubelet version in worker.yaml."
  jq -e --arg k8s "$version" --arg os "Talos ($TALOS_VERSION)" \
    'all(.items[]; .status.nodeInfo.kubeletVersion == $k8s and .status.nodeInfo.osImage == $os)' <<<"$live" >/dev/null \
    || fail "Live versions differ from the launch profile. Review the AMI and machine configs first."
}

scale_workers() {
  check_health
  init_and_validate
  plan_dir="$(mktemp -d "$CONFIG_DIR/.scale-XXXXXX")"
  trap 'rm -f -- "$plan_dir/scale.tfplan"; rmdir -- "$plan_dir"' EXIT
  local plan="$plan_dir/scale.tfplan" change action key count node uid ip current
  tf plan -var=provision_nodes=true -var="machine_config_dir=$CONFIG_DIR" -out="$plan"
  change="$(tf show -json "$plan" | worker_change)" || fail "Unsafe scale plan. No changes applied."
  if jq -e '.observed_drift | length > 0' <<<"$change" >/dev/null; then
    echo "Observed state updates (not planned infrastructure changes):"
    jq -r '.observed_drift[] | "\(.address): \(.fields | join(", "))"' <<<"$change"
  fi
  action="$(jq -r .action <<<"$change")"
  if [[ "$action" == none ]]; then echo "No worker changes planned."; return; fi
  key="$(jq -r .key <<<"$change")"
  count="$(jq '[.[] | select(.role == "worker")] | length' <<<"$inventory")"
  if [[ "$action" == create ]]; then
    [[ "$key" == "worker-$((count + 1))" ]] || fail "Only the next worker index can be added."
    check_launch_profile
  else
    [[ "$key" == "worker-$count" ]] || fail "Only the highest-index worker can be removed."
    ip="$(jq -er .ip <<<"$change")"
    [[ "$(jq -er --arg key "$key" '.[$key].private_ip' <<<"$inventory")" == "$ip" &&
       "$(jq -er --arg key "$key" '.[$key].id' <<<"$inventory")" == "$(jq -er .id <<<"$change")" ]] || fail "Planned worker identity differs from Terraform inventory."
    node="$(node_for_ip "$ip")"
    uid="$(jq -er .metadata.uid <<<"$node")"
    node="$(jq -er .metadata.name <<<"$node")"
  fi
  tf show "$plan"
  confirm "Review $action $key, AWS cost and workload/backup impact." scale
  if [[ "$action" == delete ]]; then
    [[ "$(kube get node "$node" -o jsonpath='{.metadata.uid}')" == "$uid" ]] || fail "Worker identity changed."
    # Do not override PodDisruptionBudgets, unmanaged pods or emptyDir protection.
    kube drain "$node" --ignore-daemonsets --timeout=5m || fail "Drain failed. No Terraform apply. Inspect the cordoned worker."
  fi
  tf apply "$plan" || fail "Apply failed. Inspect Terraform state and any cordoned node before recovery."
  if [[ "$action" == delete ]]; then
    tf output -json nodes | jq -e --arg key "$key" 'has($key) | not' >/dev/null || fail "Worker still exists in state."
    current="$(kube get node "$node" --ignore-not-found -o jsonpath='{.metadata.uid}')"
    if [[ -n "$current" ]]; then
      [[ "$current" == "$uid" ]] || fail "Node identity changed. Do not delete it automatically."
      kube delete node "$node"
    fi
  fi
  wait_expected_nodes "$(expected_node_ips)"
  check_health
  kube get nodes -o wide
}

# Start with patch upgrades only. Never downgrade.
check_patch_version() {
  local from="$1" to="$2" major minor patch
  [[ "$from" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] || fail "Unknown current version: $from"
  major="${BASH_REMATCH[1]}" minor="${BASH_REMATCH[2]}" patch="${BASH_REMATCH[3]}"
  [[ "$to" =~ ^v${major}\.${minor}\.([0-9]+)$ ]] || fail "Use a reviewed newer patch in the same minor version."
  (( 10#${BASH_REMATCH[1]} > 10#$patch )) || fail "Target must be newer than $from."
}

mark_upgrade() {
  printf '%s\n' "$1" >> "$CONFIG_DIR/day2-upgrade"
}

# The authenticated admin can reach the public control plane. Talos upgrade
# commands fetch a fresh kubeconfig, so set the reachable TLS-valid endpoint.
upgrade_endpoint() {
  local endpoint="${K8S_UPGRADE_ENDPOINT:-https://$public_ip:6443}" host
  [[ "$endpoint" =~ ^https://([[:alnum:].-]+):[0-9]+/?$ ]] || fail "Use a TLS-valid https://host:port for K8S_UPGRADE_ENDPOINT."
  host="${BASH_REMATCH[1]}"
  kube --request-timeout=15s --server="$endpoint" --tls-server-name="$host" get --raw=/readyz >/dev/null \
    || fail "Upgrade endpoint is not reachable with valid TLS. Set K8S_UPGRADE_ENDPOINT to a reachable TLS-valid API URL."
  printf '%s\n' "$endpoint"
}

upgrade_os() {
  check_health
  local key="${NODE:-}" target="${TARGET_VERSION:-}" ip name current actual endpoint
  [[ "$key" =~ ^(control-plane|worker)-[1-9][0-9]*$ ]] || fail "Set NODE to a Terraform key, for example worker-1."
  ip="$(jq -er --arg key "$key" '.[$key].private_ip | strings' <<<"$inventory")"
  name="$(node_for_ip "$ip" | jq -er .metadata.name)"
  current="$(node_for_ip "$ip" | jq -er '.status.nodeInfo.osImage | capture("^Talos \\((?<version>v[0-9]+\\.[0-9]+\\.[0-9]+)\\)$").version')"
  check_patch_version "$current" "$target"
  local args=(--talos-version "$target")
  if [[ -n "${OS_IMAGE:-}" ]]; then
    [[ "$OS_IMAGE" == *":$target" ]] || fail "OS_IMAGE must be the reviewed installer image tagged $target."
    args=(--image "$OS_IMAGE")
  fi
  endpoint="$(upgrade_endpoint)" || fail "Cannot use the Kubernetes API for node drain."
  args+=(--k8s-endpoint "$endpoint")
  confirm "Upgrade $key from $current to $target? Confirm verified etcd, config and workload backups and maintenance window." upgrade
  mark_upgrade "OS $key $target"
  talos -n "$ip" upgrade "${args[@]}" --drain=true --wait=true --timeout=30m
  wait_expected_nodes "$(expected_node_ips)"
  check_health
  actual="$(kube get node "$name" -o jsonpath='{.status.nodeInfo.osImage}')"
  [[ "$actual" == "Talos ($target)" ]] || fail "Node has not reported the target OS version."
  kube get nodes -o wide
}

upgrade_k8s() {
  check_health
  local target="${TARGET_VERSION:-}" current endpoint
  current="$(kube version -o json | jq -er .serverVersion.gitVersion)"
  check_patch_version "$current" "$target"
  jq -e --arg version "$current" 'all(.items[]; .status.nodeInfo.kubeletVersion == $version)' <<<"$live" >/dev/null \
    || fail "Kubelets are not all on $current. Inspect the current upgrade state."
  local args=(--to "${target#v}" --with-docs=false --with-examples=false)
  endpoint="$(upgrade_endpoint)" || fail "Cannot use the Kubernetes API for upgrade."
  args+=(--endpoint "$endpoint")
  talos -n "$private_ip" upgrade-k8s "${args[@]}" --dry-run=true
  confirm "Upgrade Kubernetes $current to $target? Confirm verified etcd, config and workload backups and maintenance window." upgrade
  mark_upgrade "Kubernetes $target"
  talos -n "$private_ip" upgrade-k8s "${args[@]}"
  wait_expected_nodes "$(expected_node_ips)"
  check_health
  [[ "$(kube version -o json | jq -er .serverVersion.gitVersion)" == "$target" ]] || fail "API server has not reported the target version."
  jq -e --arg version "$target" 'all(.items[]; .status.nodeInfo.kubeletVersion == $version)' <<<"$live" >/dev/null \
    || fail "Not every kubelet reports the target version."
  kube get nodes -o wide
}

cert_status() {
  check_client
  command -v openssl >/dev/null || fail "Install OpenSSL for certificate inspection."
  cert_dir="$(mktemp -d "$CONFIG_DIR/.cert-XXXXXX")"
  trap 'rm -f -- "$cert_dir/ca.crt"; rmdir -- "$cert_dir"' EXIT
  kube config view --raw --minify --flatten -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d > "$cert_dir/ca.crt"
  echo "Kubernetes CA:"
  openssl x509 -in "$cert_dir/ca.crt" -noout -dates
  echo "Administrator kubeconfig client certificate:"
  kube config view --raw --minify --flatten -o jsonpath='{.users[0].user.client-certificate-data}' | base64 -d | openssl x509 -noout -dates
  echo "Kubernetes API server certificate (control-plane-1):"
  if ! timeout 15s openssl s_client -connect "$public_ip:6443" -servername "$dns" \
      -verify_hostname "$dns" -verify_return_error -CAfile "$cert_dir/ca.crt" </dev/null |
      openssl x509 -noout -dates; then
    fail "API TLS verification failed. Check time, network and CA/server certificate via authenticated Talos diagnostics. Do not bypass TLS."
  fi
}

if [[ "${BASH_SOURCE[0]}" != "$0" ]]; then return; fi
check_cluster
case "${1:-}" in
  scale-workers) scale_workers ;;
  upgrade-os) upgrade_os ;;
  upgrade-k8s) upgrade_k8s ;;
  cert-status) cert_status ;;
  renew-kubeconfig) run_stage kubeconfig ;;
  *) fail "Unknown cluster lifecycle operation." ;;
esac
