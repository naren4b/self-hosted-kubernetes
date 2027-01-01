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

check_patch_version v1.36.8 v1.36.9
if (check_patch_version v1.36.8 v1.37.0); then exit 1; fi
if (check_patch_version v1.36.8 v1.36.7); then exit 1; fi

# Mock a healthy two-node cluster and confirm unsafe or failed drain never applies.
CONFIG_DIR="$tmp"
inventory='{"control-plane-1":{"role":"control-plane","id":"i-cp","private_ip":"192.0.2.1"},"worker-1":{"role":"worker","id":"i-test","private_ip":"192.0.2.2"}}'
live='{"items":[{"metadata":{"name":"cp","uid":"cp-uid","labels":{"node-role.kubernetes.io/control-plane":""}},"spec":{},"status":{"addresses":[{"type":"InternalIP","address":"192.0.2.1"}],"conditions":[{"type":"Ready","status":"True"}],"nodeInfo":{"kubeletVersion":"v1.36.8","osImage":"Talos (v1.15.0)"}}},{"metadata":{"name":"worker","uid":"worker-uid","labels":{}},"spec":{},"status":{"addresses":[{"type":"InternalIP","address":"192.0.2.2"}],"conditions":[{"type":"Ready","status":"True"}],"nodeInfo":{"kubeletVersion":"v1.36.8","osImage":"Talos (v1.15.0)"}}}]}'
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

echo "Day 2 safety tests passed."
