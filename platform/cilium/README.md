# Cilium

Shared CNI installer for new Kubernetes clusters. The chart is pinned to 1.20.6 (Kubernetes 1.36 compatibility). It uses Kubernetes PodCIDR IP address management, VXLAN, kube-proxy and Hubble Relay. N42 will own Gateway API separately.

- Talos: the Make workflow calls this installer during bootstrap and supplies Talos-specific values.
- Ubuntu: use the same installer after kubeadm init, with a non-overlapping Pod CIDR configured and no other CNI installed. Pass an empty OS values argument if no overlay is needed. The Ubuntu track still needs live validation. Talos rollout and eight Ready nodes were observed on 2027-01-01; cross-node connectivity and DNS tests are pending.

```bash
# From the repository root, for a fresh cluster with API access and expected node count.
bash platform/cilium/install.sh install "$KUBECONFIG" "" "$EXPECTED_NODE_COUNT"
# After nodes register and become Ready:
bash platform/cilium/install.sh verify "$KUBECONFIG"
```

Prerequisites: Helm 4, kubectl, jq; nodes must reach the image registries and each other. Allow VXLAN UDP 8472 and Hubble TCP 4244 between cluster nodes (not from the internet). The AWS shared module already permits traffic between node security groups.

Verify cross-node Pod traffic, DNS and NetworkPolicy before deploying workloads. Do not run this installer as a migration from another CNI or as a chart upgrade.

- [Cilium Kubernetes compatibility](https://docs.cilium.io/en/stable/network/kubernetes/compatibility/)
- [Cilium on Talos](https://docs.siderolabs.com/kubernetes-guides/cni/deploying-cilium)
