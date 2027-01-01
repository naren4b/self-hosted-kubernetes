#!/usr/bin/env bash
# Offline safety tests; no AWS or cluster access.
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/day2.sh"

tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT

plan() {
  jq -n --arg address "$1" --argjson actions "$2" \
    '{resource_changes:[{mode:"managed",address:$address,change:{actions:$actions,before:{id:"i-test",private_ip:"192.0.2.2"}}}]}'
}
worker='module.infrastructure.aws_instance.node["worker-1"]'
cp='module.infrastructure.aws_instance.node["control-plane-1"]'
[[ "$(plan "$worker" '["create"]' | worker_change | jq -r .action)" == create ]]
[[ "$(plan "$worker" '["delete"]' | worker_change | jq -r .action)" == delete ]]
[[ "$(echo '{"resource_changes":[]}' | worker_change | jq -r .action)" == none ]]
if plan "$cp" '["delete"]' | worker_change; then exit 1; fi
if plan "$worker" '["delete","create"]' | worker_change; then exit 1; fi
if plan "$worker" '["update"]' | worker_change; then exit 1; fi
if plan "$worker" '["delete"]' | jq '.resource_changes += .resource_changes' | worker_change; then exit 1; fi
if plan "$worker" '["create"]' | jq '.resource_drift=[{change:{actions:["update"]}}]' | worker_change; then exit 1; fi


# Terraform can refresh computed EC2 attributes without planning any resource update.
refresh="$(jq -n --arg address "$cp" '{
  address:$address,mode:"managed",change:{actions:["update"],
  before:{id:"i-cp",private_ip:"192.0.2.1",public_ip:"198.51.100.1",ami:"ami-test",root_block_device:[{volume_id:"vol-test",volume_size:50,encrypted:true}],public_dns:""},
  after:{id:"i-cp",private_ip:"192.0.2.1",public_ip:"198.51.100.1",ami:"ami-test",root_block_device:[{volume_id:"vol-test",volume_size:50,encrypted:true}],public_dns:"example.test"}}}')"
valid_plan="$(plan "$worker" '["create"]' | jq --argjson refresh "$refresh" '.resource_drift=[$refresh]')"
[[ "$(worker_change <<<"$valid_plan" | jq -r .action)" == create ]]
[[ "$(worker_change <<<"$valid_plan" | jq -r '.observed_drift[0].fields[]')" == public_dns ]]
# Reproduce simultaneous state refresh for both an existing worker and control plane.
[[ "$(jq --arg address "$worker" '.resource_drift += [(.resource_drift[0] | .address=$address)]' <<<"$valid_plan" | worker_change | jq -r '.observed_drift | length')" == 2 ]]
# A refreshed attribute is not permission to update existing instances.
if jq '.resource_changes += [{mode:"managed",address:"other",change:{actions:["update"]}}]' <<<"$valid_plan" | worker_change; then exit 1; fi
for field in id private_ip public_ip ami subnet_id user_data iam_instance_profile; do
  if jq --arg field "$field" '.resource_drift[0].change.after[$field]="unexpected"' <<<"$valid_plan" | worker_change; then exit 1; fi
done
if jq '.resource_drift[0].change.after.root_block_device[0].volume_size=100' <<<"$valid_plan" | worker_change; then exit 1; fi
if jq '.resource_drift[0].change.after.metadata_options=[{"http_tokens":"optional"}]' <<<"$valid_plan" | worker_change; then exit 1; fi
if jq '.resource_drift[0].change.actions=["delete"]' <<<"$valid_plan" | worker_change; then exit 1; fi

check_patch_version v1.36.8 v1.36.9
if (check_patch_version v1.36.8 v1.37.0); then exit 1; fi
if (check_patch_version v1.36.8 v1.36.7); then exit 1; fi

# Mock a healthy two-node cluster and confirm unsafe or failed drain never applies.
CONFIG_DIR="$tmp"
inventory='{"control-plane-1":{"role":"control-plane","id":"i-cp","private_ip":"192.0.2.1"},"worker-1":{"role":"worker","id":"i-test","private_ip":"192.0.2.2"}}'
live='{"items":[{"metadata":{"name":"cp","uid":"cp-uid","labels":{"node-role.kubernetes.io/control-plane":""}},"spec":{},"status":{"addresses":[{"type":"InternalIP","address":"192.0.2.1"}],"conditions":[{"type":"Ready","status":"True"}],"nodeInfo":{"kubeletVersion":"v1.36.8","osImage":"Talos (v1.14.8)"}}},{"metadata":{"name":"worker","uid":"worker-uid","labels":{}},"spec":{},"status":{"addresses":[{"type":"InternalIP","address":"192.0.2.2"}],"conditions":[{"type":"Ready","status":"True"}],"nodeInfo":{"kubeletVersion":"v1.36.8","osImage":"Talos (v1.14.8)"}}}]}'
mock_live="$live"
mock_inventory="$inventory"
printf 'kind: KubeletConfig\nimage: ghcr.io/siderolabs/kubelet:v1.36.8\n' > "$CONFIG_DIR/worker.yaml"
tf() {
  case "$1" in
    output) printf '%s\n' "$mock_inventory" ;;
    plan) : ;;
    show) if [[ "$2" == -json ]]; then cat "$tmp/plan.json"; fi ;;
    apply) touch "$tmp/applied" ;;
    *) return 1 ;;
  esac
}
kube() {
  case "$*" in
    *'get nodes -o json') printf '%s\n' "$mock_live" ;;
    *'get node worker'*) printf '%s' worker-uid ;;
    'drain worker '*) touch "$tmp/drained"; return 1 ;;
    *) return 1 ;;
  esac
}
check_nodes
if (mock_live="$(jq '.items[1].status.conditions[0].status="False"' <<<"$mock_live")"; check_nodes); then exit 1; fi
if (mock_live="$(jq '.items[1].spec.unschedulable=true' <<<"$mock_live")"; check_nodes); then exit 1; fi
check_launch_profile
touch "$CONFIG_DIR/day2-upgrade"
if (check_launch_profile); then exit 1; fi
rm "$CONFIG_DIR/day2-upgrade"

# The health RPC runs on the control plane, not the local admin machine.
private_ip=192.0.2.1
selected_cni=flannel
check_client() { :; }
kube() {
  case "$*" in
    *'get --raw=/readyz') echo ok ;;
    *'get nodes -o json') printf '%s\n' "$mock_live" ;;
    *'get node worker'*) printf '%s' worker-uid ;;
    'drain worker '*) touch "$tmp/drained"; return 1 ;;
    *) return 1 ;;
  esac
}
talos() {
  [[ "$*" == '-n 192.0.2.1 health --server=true --k8s-endpoint=https://127.0.0.1:6443 --control-plane-nodes 192.0.2.1 --worker-nodes 192.0.2.2 --wait-timeout=3m' ]] || return 1
  touch "$tmp/health-called"
  [[ "${HEALTH_FAIL:-0}" == 0 ]]
}
check_health
[[ -e "$tmp/health-called" ]]
if (HEALTH_FAIL=1; check_health); then exit 1; fi


init_and_validate() { :; }
confirm() { :; }
plan "$cp" '["delete"]' > "$tmp/plan.json"
if (scale_workers); then exit 1; fi
[[ ! -e "$tmp/applied" && ! -e "$tmp/drained" ]]
plan "$worker" '["delete"]' > "$tmp/plan.json"
if (scale_workers); then exit 1; fi
[[ ! -e "$tmp/applied" && -e "$tmp/drained" ]]


# Prefer the reachable public endpoint and verify TLS using that endpoint's host.
(
  public_ip=198.51.100.1
  unset K8S_UPGRADE_ENDPOINT
  kube() {
    [[ "$*" == '--request-timeout=15s --server=https://198.51.100.1:6443 --tls-server-name=198.51.100.1 get --raw=/readyz' ]]
  }
  [[ "$(upgrade_endpoint)" == https://198.51.100.1:6443 ]]
  K8S_UPGRADE_ENDPOINT=https://api.example.test:6443
  kube() {
    [[ "$*" == '--request-timeout=15s --server=https://api.example.test:6443 --tls-server-name=api.example.test get --raw=/readyz' ]]
  }
  [[ "$(upgrade_endpoint)" == "$K8S_UPGRADE_ENDPOINT" ]]
  if (K8S_UPGRADE_ENDPOINT=http://api.example.test:6443; upgrade_endpoint); then exit 1; fi
  kube() { return 1; }
  if (upgrade_endpoint); then exit 1; fi
)


# The release branch must generate matching older secrets, config and installer.
(
  unset TALOS_VERSION KUBERNETES_VERSION
  # Source the setup functions again with the release defaults.
  source "$TALOS_DIR/install.sh"
  [[ "$TALOS_VERSION" == v1.14.8 && "$KUBERNETES_VERSION" == 1.36.8 ]]
  calls=0
  talosctl() {
    (( calls += 1 ))
    case "$calls" in
      1) [[ "$*" == 'gen secrets --talos-version v1.14.8 -o secrets.yaml' ]] ;;
      2) [[ "$*" == *'--talos-version v1.14.8'* &&
            "$*" == *'--kubernetes-version 1.36.8'* &&
            "$*" == *'--install-image factory.talos.dev/aws-installer/'*':v1.14.8'* ]] ;;
      *) return 1 ;;
    esac
  }
  generate_machine_configs test https://api.example.test:6443 api.example.test
  [[ "$calls" == 2 ]]
  if (TALOS_VERSION=v1.15.0; check_new_profile); then exit 1; fi
  if (KUBERNETES_VERSION=1.38.0; check_new_profile); then exit 1; fi
)

echo "Cluster lifecycle and version-profile safety tests passed."
