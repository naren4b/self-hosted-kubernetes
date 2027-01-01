# Cluster Lifecycle Management

Use this guide after Kubernetes is installed and healthy. This runbook covers infrastructure, Talos and Kubernetes, not application delivery.

## 1. Operations checklist

| Operation | Owner / tool | When |
| --- | --- | --- |
| Node, API, etcd, DNS and network health | talosctl, kubectl, monitoring | Continuous |
| CPU, memory, disk, network capacity and AWS cost | Monitoring, Terraform, AWS | Regular review |
| etcd, machine configuration, secrets and volume backups | talosctl, backup tooling | Scheduled; before changes |
| OS security patches and upgrades | talosctl | On supported releases or security advisories |
| Kubernetes, CNI, CSI and other cluster add-on upgrades | talosctl, kubectl, Helm | Planned maintenance |
| Node addition, replacement and removal | Terraform, talosctl, kubectl | Capacity or failure |
| Network, storage, IAM and security group changes | Terraform, Kubernetes configuration | As required |
| Configuration drift and machine configuration changes | Terraform plan, talosctl patch | Regular review / planned changes |
| Client certificate renewal, CA rotation and RBAC review | talosctl, kubectl | Before expiry / security event |
| IRSA signing keys and IAM role review (optional) | talosctl, AWS, Terraform | Policy / security event |
| Incident diagnostics and disaster recovery drills | talosctl, kubectl, backup tools | Incident / scheduled drill |

Talos manages OS services and node certificates, but does not operate the cluster for you. The platform team owns availability, capacity, security, backups and recovery.

## 2. Prepare and check health

Use the authenticated Talos and Kubernetes configs from [installation](README.md). Run from the repository root. For the default lab, use these paths; change them for a custom cluster. Set CP_IP to the control plane's private node IP, NODE_IP to the intended node. Keep the configured reachable Talos endpoint (public control plane IP in Phase 1).

```bash
export TALOSCONFIG="$PWD/talos/.local/aws-userdata/talosconfig"
export KUBECONFIG="$PWD/talos/.local/aws-userdata/kubeconfig"
umask 077
talosctl config info
talosctl -n "$CP_IP" health --server=true --k8s-endpoint=https://127.0.0.1:6443
kubectl get nodes -o wide
kubectl get pods -A
kubectl get --raw='/readyz'
talosctl -n "$CP_IP" etcd members
```

The server-side Talos health check targets the local Kubernetes API to avoid NLB self-connections (AWS NLB hairpinning). TLS still verifies the API certificate. The Make targets also check the separate admin kubeconfig, expected Kubernetes nodes and CNI rollouts.

```mermaid
flowchart LR
    A[Admin machine] -->|TLS via public IP| B[Control plane API]
    C[Talos server-side health] -->|TLS via loopback| B
    D[Private cluster nodes] -->|Internal cluster endpoint| E[API NLB]
    E --> B
```

For diagnostics: `talosctl -n "$NODE_IP" service`, `talosctl -n "$NODE_IP" logs kubelet`, `talosctl -n "$NODE_IP" dmesg`, and `kubectl get events -A`. Do not publish raw logs or secret-bearing configuration.

## 3. Certificate rotation

| Credential | Lifecycle |
| --- | --- |
| Talos API, Kubernetes and etcd server certificates | Talos rotates automatically |
| Kubelet certificates | Restart kubelet at least annually (upgrade/reboot is sufficient) |
| talosconfig and kubeconfig client certificates | Administrator renews; default validity is one year |
| Talos API, Kubernetes API and etcd root CAs | Administrator rotates; default roots valid for 10 years |
| Service account token signing keys (IRSA) | Separate administrator-managed key rotation |
| Ingress / admission webhook TLS | Manage separately with the relevant certificate controller |

### Check and renew client access

```bash
make -C talos cert-status
make -C talos renew-kubeconfig
```

```mermaid
flowchart TD
    A[Check certificates] --> B{Which certificate?}
    B -->|Server TLS| C[Talos rotates automatically]
    B -->|Admin kubeconfig| D[Request fresh certificate via Talos API]
    D --> E[Verify API with new kubeconfig]
    E --> F[Replace local kubeconfig]
    B -->|Root CA| G[Separate reviewed CA rotation]
```

The first command checks the CA, administrator client and control-plane-1 API server certificate dates with verified TLS (requires OpenSSL). The second obtains a fresh admin kubeconfig using the valid Talos API credential and tests it before replacing the old local file. It also works when only the Kubernetes client certificate has expired. Server certificates renew automatically; keep kubelet restarted at least annually. If the server certificate or CA is already expired, inspect time and certificate health through the authenticated Talos API and use the official recovery procedure. Never disable TLS validation.

Renew the Talos admin client separately:

Use a valid os:admin credential. Set OPS_DIR to a new protected directory outside Git (inside talos/.local is suitable). Retain a working admin credential until the new one is tested.

```bash
mkdir -m 700 -p "$OPS_DIR"
talosctl -n "$CP_IP" config new "$OPS_DIR/talosconfig-new" \
  --roles os:admin --crt-ttl 720h
talosctl --talosconfig "$OPS_DIR/talosconfig-new" \
  --endpoints "$TALOS_ENDPOINT" -n "$CP_IP" version

```

Set TALOS_ENDPOINT to the reachable Talos API endpoint. Preserve the correct endpoint/node settings on the new config before replacing it. Use os:reader for read-only access. For a custom installation directory, set TALOS_CONFIG_DIR when running install.sh. If the Talos client has already expired, recover using the current protected secrets bundle or control plane configuration per the [certificate management guide](https://docs.siderolabs.com/talos/v1.15/security/cert-management). Do not use insecure mode to bypass authentication.

### Rotate root CAs

Rotate near expiry or when revocation is required. The process trusts both CAs, changes the issuing CA, renews certificates and removes old trust. The old client files become invalid for the rotated API.

Take a verified etcd snapshot and protected configuration/secret backups first. Check access to every node and plan a maintenance window. Preview **one** applicable CA rotation at a time:

```bash
# Talos API CA
talosctl -n "$CP_IP" rotate-ca --dry-run=true \
  --talos=true --kubernetes=false
# Kubernetes API CA
talosctl -n "$CP_IP" rotate-ca --dry-run=true \
  --talos=false --kubernetes=true
# etcd CA (v1.15+ machine configuration with EtcdCAConfig and EtcdMemberConfig)
talosctl -n "$CP_IP" rotate-ca --dry-run=true \
  --talos=false --kubernetes=false --etcd=true
```

The command covers the whole cluster. If discovery is disabled, specify all control plane and worker IPs explicitly. Only after review and approval, follow the [CA rotation procedure](https://docs.siderolabs.com/talos/v1.15/security/ca-rotation) to execute with --dry-run=false. Write the new talosconfig to a protected new path using --output, test it and replace the active client file before any subsequent operation. Refresh other clients, run `make -C talos renew-kubeconfig` after Kubernetes CA rotation, and restart affected API clients as required.

Update the protected secrets bundle from the current machine configs using the official procedure. Refresh the desired machine configs for future EC2 user data, preserving cluster identity and node-specific settings. Review Terraform plans for replacement before applying anything; do not recreate instances just to rotate a CA. Kubernetes and etcd CA rotation can interrupt the single-control-plane lab. Kubernetes aggregator CA is a separate trust domain.

### IRSA / OIDC signing keys (optional)

This is not TLS CA rotation. Generate a new key pair in a separate protected directory. Publish old and new public keys in the [common AWS workload identity Terraform stack](../platform/aws-workload-identity/) JWKS and configure all Kubernetes API servers to accept both (Talos `KubeServiceAccountConfig.accepted.publicKeys`). Verify publication and allow for STS caching before switching `issuer.privateKey` on all control planes. Retain the old verification key until old tokens expire and clients refresh; then remove it from both places. Verify fresh tokens, expected IAM permissions and denied access throughout. Keep the issuer URL and IAM role trust unchanged. For compromise, use an incident-specific revocation plan. Updating Secrets Manager alone does not change the cluster signing key.

## 4. Scale and upgrade

```bash
# Edit worker_count in talos/terraform/terraform.tfvars by one.
make -C talos scale-workers

# Set these variables to published, compatible newer patch versions (v prefix).
make -C talos upgrade-os NODE=worker-1 TARGET_VERSION="$TALOS_TARGET"
make -C talos upgrade-k8s TARGET_VERSION="$K8S_TARGET"
```

### Scale workers

```mermaid
flowchart TD
    A[Change worker_count in tfvars] --> B[Check cluster health]
    B --> C[Generate saved Terraform plan]
    C --> D{Exactly one safe worker change?}
    D -->|No| E[Abort]
    D -->|Yes, approved| F{Scale direction}
    F -->|Add| G[Launch EC2 with existing machine config]
    G --> H[Worker joins cluster and Cilium starts]
    F -->|Remove| I[Cordon and drain highest-index worker]
    I --> J[Terraform terminates worker]
    J --> K[Remove stale Kubernetes node]
    H --> L[Verify inventory and health]
    K --> L
```

- Scale one worker at a time. The saved Terraform plan must contain only one worker creation or deletion, with no replacements or other infrastructure changes. Terraform may report observed EC2 state updates separately from planned actions. Review the reported field names; only updates preserving node identity, launch, network and disk security settings are accepted. Other drift stops the operation. Scale-down drains the highest-index worker, respecting PodDisruptionBudgets and local data protection, before termination and stale Kubernetes node removal. If drain or apply fails, inspect state and the cordoned node before retrying. Arbitrary worker deletion and control plane scaling are not automated.

### Upgrade Kubernetes

```mermaid
flowchart TD
    A[Check health and compatible target version] --> B[Verify reachable TLS API endpoint]
    B --> C[talosctl upgrade-k8s dry run]
    C --> D{Approved with backups?}
    D -->|No| E[Abort]
    D -->|Yes| F[Update control plane component images]
    F --> G[Reconcile bootstrap manifests]
    G --> H[Update kubelet on all nodes]
    H --> I[Verify API, node versions and Cilium]
    I --> J[Same Talos OS and EC2 instances]
```

### Upgrade Talos OS

```mermaid
flowchart TD
    A[Check health, backups and compatible image] --> B[Select one node]
    B --> C[Approve and drain node]
    C --> D[Install new Talos OS image]
    D --> E[Reboot into new image]
    E --> F{Boot successful?}
    F -->|Yes| G[Rejoin and verify node health]
    G --> H[Next control plane or worker]
    F -->|No| I[Rollback to previous OS image]
```

The OS image is replaced in place; the previous image supports rollback. Machine configuration and Kubernetes version are preserved. This differs from an immutable-node rollout that launches a new instance from a target AMI, drains the old node and terminates it. In-place upgrades still need spare workload capacity during drain. Upgrade control plane nodes one at a time, preserving etcd quorum, then workers. A single control plane has an API outage during its reboot. Kubernetes upgrades change component images without an OS replacement.

- Review the supported version matrix and release notes. Both upgrade targets accept newer patches in the same minor version only. Use a verified etcd snapshot, current config/secrets and workload backups, and a maintenance window. Upgrade Talos one node at a time using its Terraform key. For non-Image Factory installations, supply the compatible installer as `OS_IMAGE`. Kubernetes upgrade previews the changes before confirmation and upgrades the cluster. Both upgrade targets default to the public control plane API IP from Terraform, because the internal NLB is not reachable from the external admin machine. The endpoint must pass a TLS-verified readiness check. For a different reachable API URL, set `K8S_UPGRADE_ENDPOINT=https://host:port`. If TLS fails, use an approved reachable endpoint; never disable verification. Use a kubectl client within one minor version of the server.
- The commands check the inventory, API, node health and CNI rollouts before/after changes. Upgrading control-plane-1 may interrupt remote access. If an upgrade is interrupted, inspect the original operation and follow the official recovery procedure rather than running another change. Never bootstrap again.
- Upgrades change live versions, not the launch AMI or original EC2 user data. A local marker blocks further worker creation after an upgrade until the launch profile is reconciled through a reviewed migration. After manual upgrades or CA rotation, also reconcile the original launch configuration before adding nodes. Do not edit generated user data and blindly apply a replacement plan.
- Control plane scaling, minor-version upgrades and AMI/config migration need separate plans.

### Security patch lifecycle

Talos distributes security fixes for its kernel and bundled OS components as new OS images, not individual package updates. Review [Talos releases](https://github.com/siderolabs/talos/releases) and [security advisories](https://github.com/siderolabs/talos/security/advisories), select a compatible patched release, take backups, and roll out one node at a time. Use `upgrade-os` for Talos, `upgrade-k8s` for Kubernetes, separate Helm upgrades for Cilium, and rebuilt images for application vulnerabilities. The operator schedules and validates patches; patch deployment is not automatic.

## 5. Backup and restore

```bash
talosctl -n "$CP_IP" etcd snapshot "$OPS_DIR/db.snapshot"
```

Back up the current machine configurations, cluster secrets, Terraform state and workload persistent data separately. Store encrypted backups off the nodes with restricted access, define recovery objectives, and test restoration. An etcd snapshot does not contain application volume data. Follow the official disaster recovery guide for quorum loss and restore.

## References

- [Talos certificate management](https://docs.siderolabs.com/talos/v1.15/security/cert-management)
- [CA rotation](https://docs.siderolabs.com/talos/v1.15/security/ca-rotation)
- [Service account signing keys](https://docs.siderolabs.com/talos/v1.15/reference/configuration/kubernetes/kubeserviceaccountconfig)
- [Talos upgrades](https://docs.siderolabs.com/talos/v1.15/configure-your-talos-cluster/lifecycle-management/upgrading-talos)
- [Kubernetes upgrades](https://docs.siderolabs.com/kubernetes-guides/advanced-guides/upgrading-kubernetes)
- [Disaster recovery](https://docs.siderolabs.com/talos/v1.15/build-and-extend-talos/cluster-operations-and-maintenance/disaster-recovery)

## 6. Validation

Observed in disposable AWS EC2 labs on 2027-01-01. See [initial setup results](README.md#2-verify).

| Operation | Result |
| --- | --- |
| Cluster creation | Talos v1.15.0 / Kubernetes v1.36.8 / Cilium v1.20.6 reached Ready with 1 control plane + 1 worker and 3 control planes + 5 workers. |
| Certificate expiry and TLS verification | Passed. API and administrator certificates valid for about one year; Kubernetes CA about ten years. |
| Administrator kubeconfig renewal | Passed. New client certificate issued; CA and API server certificate dates unchanged; both nodes Ready. |
| Worker scale-up | Passed. 1 control plane + 1 worker became 1 control plane + 2 workers; all Ready; existing node names and ages retained. |
| Worker scale-down | Operator confirmed completion back to one worker; detailed output not supplied. |
| Kubernetes patch upgrade | Passed. Fresh v1.36.7 cluster upgraded to v1.36.8 using the public API endpoint override. Both nodes Ready; Talos v1.15.0 unchanged. |
| Talos OS patch upgrade | Passed. Both nodes upgraded from v1.14.8 to v1.14.9, first control plane then worker; kernel changed from 6.18.67 to 6.18.70, containerd remained 2.3.8, Kubernetes remained v1.36.8. Both nodes Ready. Automatic upgrade endpoint selection was used. |
| Instance reuse during OS upgrade | Both EC2 instances were running with launch times before the upgrade. Kubernetes node names and ages persisted. The original EC2 ID snapshot was not captured, so an exact before/after ID comparison was not performed. |
| Pending | HA failover, OS upgrade on v1.15.x, automatic endpoint selection for Kubernetes upgrade, minor-version upgrades, root CA rotation, rollback/recovery, IRSA, and workload connectivity/DNS tests. |

### Version-pinned OS upgrade test

The current release stays on `main` (Talos v1.15.0 / Kubernetes v1.36.8). The older baseline is isolated in [release/talos-v1.14.8-k8s-v1.36.8](https://github.com/naren4b/self-hosted-kubernetes/tree/release/talos-v1.14.8-k8s-v1.36.8), with the matching pinned [tag](https://github.com/naren4b/self-hosted-kubernetes/tree/talos-v1.14.8-k8s-v1.36.8). The branch pins secret/config generation and validates the official AMI. Talos 1.14 is past community support; use the older version only for this disposable test.

```bash
git fetch origin --tags
git worktree add --detach ../talos-os-test talos-v1.14.8-k8s-v1.36.8
cd ../talos-os-test
unset TALOS_VERSION KUBERNETES_VERSION TALOS_CONFIG_DIR TALOSCONFIG KUBECONFIG
make -C talos ami
test -e talos/terraform/terraform.tfvars || \
  cp talos/terraform/terraform.tfvars.example talos/terraform/terraform.tfvars
```

Set the returned v1.14.8 AMI ID, trusted admin CIDR, one control plane and one worker in the test worktree's tfvars. Keep state and generated credentials independent of `main`. Create the test cluster using `make -C talos create` and verify both nodes Ready. For another Kubernetes patch test, create a separate fresh main-profile lab using `KUBERNETES_VERSION=1.36.7 make -C talos create`, then upgrade to v1.36.8.

For the Talos upgrade test, keep the original ID snapshot in a protected operations directory outside Git, along with verified backups. Set `OPS_DIR` to the absolute path of that directory first, and ensure it exists.

```bash
umask 077
terraform -chdir=talos/terraform output -json nodes \
  | jq -S 'map_values(.id)' > "$OPS_DIR/instance-ids-before.json"

make -C talos upgrade-os NODE=control-plane-1 TARGET_VERSION=v1.14.9
make -C talos upgrade-os NODE=worker-1 TARGET_VERSION=v1.14.9

terraform -chdir=talos/terraform output -json nodes \
  | jq -S 'map_values(.id)' | diff "$OPS_DIR/instance-ids-before.json" -
```

Run the worker upgrade only after the control plane is healthy. Check `kubectl get nodes -o wide`, system pods and EC2 instance status. If the original ID file is missing, the AWS instance launch times can provide evidence of instance reuse, but do not substitute for an exact ID comparison.

### Findings and fixes

| Observed problem | Resolution |
| --- | --- |
| Talos health check timed out using the internal NLB from the control plane | Likely NLB hairpinning. Server-side health checks use the local API at localhost with valid TLS; independent kubectl readiness and node checks remain. |
| Terraform rejected a scale-up plan showing 1 add, 0 changes, 0 destroys | Observed EC2 state refresh updates are distinct from planned actions. The guard permits reviewed refreshes with stable identity and security settings while still rejecting replacements and additional changes. |
| Kubernetes upgrade timed out on the private NLB from the external admin machine | Use the public control plane API with valid TLS. Both Make upgrade targets now select this endpoint automatically and verify readiness before any change. |
| kubectl client v1.38 versus server v1.36 produced a version skew warning | Use a matching v1.36.x client or a supported adjacent minor version. |
| Older test branch initially listed the latest AMI | Unset exported Talos/Kubernetes version selectors and config paths when switching profiles; use the branch-pinned lookup and verify the returned AMI name before provisioning. |

### Cleanup

Destroy only the intended test cluster from its own worktree. Preserve needed backups and remove separately installed cloud workloads first.

```bash
make -C talos destroy &&
make -C talos cleanup
terraform -chdir=talos/terraform state list
unset TALOS_VERSION KUBERNETES_VERSION TALOS_CONFIG_DIR TALOSCONFIG KUBECONFIG
```

Confirm the selected state is empty and AWS resources are removed. Keep the version branch/tag for reproducible tests. Do not remove a worktree that still contains live cluster state. Any separate main cluster requires its own approved destroy command if no longer needed. Cleanup of the OS upgrade test has not yet been confirmed.
