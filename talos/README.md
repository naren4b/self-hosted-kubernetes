# Talos v1.14.8 + Kubernetes v1.36.8: OS Upgrade Lab

Disposable test branch. Create a cluster with Talos v1.14.8, Kubernetes v1.36.8 and Cilium v1.20.6, then upgrade only Talos to v1.14.9. Talos 1.14 is past community support. Do not use this branch for production. `main` retains the current release.

```mermaid
flowchart TD
    subgraph Step1["1. Terraform"]
        A[VPC and internal API NLB] --> B[Generate CA and machine configs]
        B --> C[EC2 nodes boot from user data]
    end
    subgraph Step2["2. Talos bootstrap"]
        C --> D[Authenticated Talos API]
        D --> E[Initialize etcd once]
        E --> F[Kubernetes API ready]
        F --> G[Install Cilium]
        G --> H[All expected nodes Ready]
    end
```

## Prerequisites

Run from the repository root.

- Git, Make, Terraform 1.5+ (below 2.0), AWS CLI, curl, jq, talosctl v1.15.0 (generates v1.14-compatible configuration and supports explicit upgrade endpoint), kubectl v1.36.8 and Helm 4.
- AWS credentials with EC2 and ELB permissions, the correct region and a trusted admin IPv4 CIDR.
- Fresh Terraform state or a confirmed destroyed previous cluster, and a new configuration directory. Use separate state per cluster.

```bash
make -C talos check
make -C talos ami
cp -n talos/terraform/terraform.tfvars.example talos/terraform/terraform.tfvars
curl -4 -fsS https://ipconfig.io/
```

Set the returned Talos v1.14.8 AMI ID in `terraform.tfvars` before create. The Terraform overlay rejects any other AMI. Set `AWS_REGION` for AMI lookup if not using ap-south-1, matching the tfvars region. Use a separate clone or worktree, state and configs. Review `talos/terraform/terraform.tfvars`, especially:

| Input | Purpose |
| --- | --- |
| `region`, `ami_id`, `cluster_name` | Region-specific Talos image and cluster identity |
| `az_count`, `control_plane_count`, `worker_count` | Topology; one control plane for a lab or three across three AZs for HA testing |
| `*_instance_type`, `*_disk_size` | EC2 size and encrypted gp3 root disk size (GiB) |
| `admin_cidr` | Trusted public IPv4 CIDR, e.g. your own /32 |
| `nat_gateway_mode` | `single` for a lab, `per_az` for AZ-local NAT, or `none` with an alternative egress path |
| `enable_public_ip`, `worker_enable_public_ip` | Node placement and management access; example has public control plane, private worker |
| `vpc_cidr` | Non-overlapping VPC range |

Keep `enable_api_nlb = true`, `metadata_hop_limit = 1` and normal node provisioning enabled. See all [variables](terraform/variables.tf) and [cost estimate](terraform/cost.md).

Example topology override for a new three-control-plane, five-worker cluster:

```hcl
az_count            = 3
control_plane_count = 3
worker_count        = 5
nat_gateway_mode    = "single"
```

Before each create, verify the selected AWS account, workspace and config directory. If state is already initialized, expect no tracked resources; a genuinely new state may not yet exist. Never treat an unreadable state as empty or delete configs to bypass a guard.

```bash
terraform -chdir=talos/terraform state list
test ! -e "${TALOS_CONFIG_DIR:-$PWD/talos/.local/aws-userdata}"
```

## 1. Create

```bash
make -C talos terraform
make -C talos bootstrap
```

Or run both with `make -C talos create` (not both approaches).

- Terraform creates the network and API load balancer, generates separate control-plane and worker configs, and launches nodes with EC2 user data. Review both saved plans; the installer rejects deletion and replacement.
- Talos configures nodes on boot. User data does **not** bootstrap etcd. Confirm bootstrap once, then the script waits for the API, installs Cilium and checks every expected node plus the Cilium, Hubble and CoreDNS rollouts.

The branch pins the initial versions to Talos v1.14.8 and Kubernetes v1.36.8. Both secrets and machine configuration are generated for the selected Talos version. Existing clusters retain their saved CNI profile; no CNI migration or Kubernetes downgrade is performed.

## 2. Verify

```bash
export KUBECONFIG="${TALOS_CONFIG_DIR:-$PWD/talos/.local/aws-userdata}/kubeconfig"
kubectl cluster-info
kubectl get nodes -o wide
kubectl get pods -A
kubectl -n kube-system get ds cilium kube-proxy
kubectl -n kube-system get deploy cilium-operator hubble-relay coredns
```

The lab kubeconfig connects to the public control-plane IP but verifies TLS against the internal NLB DNS name. Workers use the stable internal API endpoint. A custom `TALOS_CONFIG_DIR` must be absolute and used for the entire lifecycle.

**Historical main-branch results (not this upgrade test), observed on 2027-01-01:** Talos v1.15.0, Kubernetes v1.36.8, 3 control planes and 5 workers Ready; 8 Cilium agents, 8 Cilium Envoy pods, 2 operators, Hubble Relay, 2 CoreDNS pods and 8 kube-proxy pods Running. All four requested rollouts succeeded. The API responded to `kubectl cluster-info` and Flannel was absent from the reported pods. Cross-node connectivity, DNS resolution, etcd failover, Talos OS upgrades and IRSA are not yet validated. Certificate inspection, kubeconfig renewal, worker scaling and Kubernetes patch upgrade results are in the [lifecycle runbook](cluster-lifecycle.md). Previous v1.38.0/Flannel labs also reached Ready nodes (1+1 and 3+5).

## 3. OS upgrade test

When both nodes are Ready on Talos v1.14.8 and Kubernetes v1.36.8, record the EC2 IDs. Take the backups described in [Cluster Lifecycle Management](cluster-lifecycle.md).

```bash
before=$(mktemp)
terraform -chdir=talos/terraform output -json nodes | jq -S 'map_values(.id)' > "$before"
make -C talos upgrade-os NODE=control-plane-1 TARGET_VERSION=v1.14.9
make -C talos upgrade-os NODE=worker-1 TARGET_VERSION=v1.14.9
kubectl get nodes -o wide
terraform -chdir=talos/terraform output -json nodes | jq -S 'map_values(.id)' | diff "$before" -
rm -f "$before"
```

Run each upgrade only after the previous one succeeds. A single control plane will temporarily interrupt API access. Expected: both nodes Ready on Talos v1.14.9 and Kubernetes v1.36.8, with unchanged EC2 IDs. The `talosctl` client can detect the original Image Factory profile from 1.14+ nodes. If automatic detection fails, inspect the node schematic and use the compatible AWS installer image as `OS_IMAGE`; see [official boot assets](https://docs.siderolabs.com/talos/v1.14/platform-specific-installations/boot-assets). Do not use an unrelated installer image.

Live result: pending. Destroy the disposable lab after validation.

## 4. Cluster lifecycle management

After the cluster is healthy, use the same state and config directory. Run one change at a time.

```bash
make -C talos cert-status
make -C talos renew-kubeconfig

# Change worker_count in terraform.tfvars by one before running:
make -C talos scale-workers

# Set TARGET_VERSION to a published, compatible newer patch (with v prefix).
make -C talos upgrade-os NODE=worker-1 TARGET_VERSION="$TALOS_TARGET"
make -C talos upgrade-k8s TARGET_VERSION="$K8S_TARGET"
```

Scaling removes only the highest-index worker, after draining it. Upgrades require a maintenance window and verified backups. Talos renews server certificates automatically; renew-kubeconfig refreshes the admin client certificate. See [Cluster lifecycle management](cluster-lifecycle.md) for limits and recovery.

## 5. Destroy and repeat

Review backups and remove any separately installed cloud-backed workloads and their cloud resources first. Confirm the intended account, workspace, tfvars and original configuration directory.

```bash
make -C talos destroy
make -C talos cleanup
unset TALOSCONFIG KUBECONFIG
```

Review and confirm the destroy plan. Cleanup requires readable, empty state, separate confirmation and verification that AWS resources are gone. It removes known generated files under `talos/.local/` and saved plans, not tfvars, state or backups. Custom paths outside this directory require manual cleanup. Only after both steps succeed and the selected config directory is removed, run `make -C talos create` again.

## Troubleshooting

- If Step 1 stops partway, inspect the state and resume the appropriate stage with `bash talos/install.sh <stage>`. Available stages: `network-plan`, `network-apply`, `config`, `plan`, `apply`, `output`.
- If bootstrap succeeded but checks timed out, rerun `make -C talos bootstrap` using the same config directory. It uses the bootstrap marker to avoid a second etcd initialization. If bootstrap success is uncertain, verify etcd state first.
- Never overwrite existing configs or regenerate cluster secrets for a running cluster.

## References

- [Machine configuration and security](machine-config-cheat-sheet.md) (including the Talos boot sequence)
- [Terraform overlay](terraform/) and [shared module](../terraform/)
- [Cluster lifecycle management](cluster-lifecycle.md): health, upgrades, certificate rotation, backup and recovery
- [Common Cilium and optional add-ons](../platform/)

Argo CD, storage and application ingress are optional, not part of cluster creation. Protect secrets, user data, state, plans and kubeconfigs; never commit them. See the [official Talos AWS guide](https://docs.siderolabs.com/talos/v1.15/platform-specific-installations/cloud-platforms/aws).
