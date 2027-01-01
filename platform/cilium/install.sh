#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION=1.20.6
action="${1:-}"
kubeconfig="${2:-}"
[[ -s "$kubeconfig" ]] || { echo "Supply a valid kubeconfig file." >&2; exit 1; }
kube=(kubectl --kubeconfig "$kubeconfig" -n kube-system)
helm_cmd=(helm --kubeconfig "$kubeconfig" --namespace kube-system)

case "$action" in
  install)
    overlay="${3:-}"
    total="${4:-}"
    [[ "$total" =~ ^[1-9][0-9]*$ ]] || { echo "Supply the expected node count." >&2; exit 1; }
    overlay_args=()
    if [[ -n "$overlay" ]]; then
      [[ -s "$overlay" ]] || { echo "Missing OS-specific values." >&2; exit 1; }
      overlay_args=(--values "$overlay")
    fi
    # Refuse an unexpected Flannel installation; this is a greenfield installer.
    flannel="$("${kube[@]}" get daemonsets -A -o json | jq -er '[.items[] | select(.metadata.name | test("flannel"; "i"))] | length')"
    [[ "$flannel" == 0 ]] || { echo "Flannel is present. Refusing CNI migration." >&2; exit 1; }
    existing="$("${helm_cmd[@]}" list --filter '^cilium$' -o json)"
    if [[ "$(jq -er 'length' <<<"$existing")" == 0 ]]; then
      replicas=2
      if (( total == 1 )); then replicas=1; fi
      "${helm_cmd[@]}" install cilium oci://quay.io/cilium/charts/cilium \
        --version "$VERSION" --values "$DIR/values.yaml" "${overlay_args[@]}" \
        --set "operator.replicas=$replicas" --timeout 5m
    elif jq -e --arg chart "cilium-$VERSION" 'length == 1 and .[0].status == "deployed" and .[0].chart == $chart' <<<"$existing" >/dev/null; then
      echo "Cilium release already installed; checking readiness."
    else
      echo "Existing Cilium release is failed, pending or a different version. Inspect Helm status; no automatic upgrade or removal." >&2
      exit 1
    fi
    ;;
  verify)
    "${kube[@]}" rollout status daemonset/cilium --timeout=300s
    "${kube[@]}" rollout status deployment/cilium-operator --timeout=300s
    "${kube[@]}" rollout status deployment/hubble-relay --timeout=300s
    "${kube[@]}" rollout status deployment/coredns --timeout=300s
    ;;
  *)
    echo "Usage: bash install.sh install KUBECONFIG OS_VALUES EXPECTED_NODE_COUNT | verify KUBECONFIG" >&2
    exit 2
    ;;
esac
