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

The OS image is replaced in place; the previous image supports rollback. Machine configuration and Kubernetes version are preserved. Upgrade control plane nodes one at a time, preserving etcd quorum, then workers. A single control plane has an API outage during its reboot. Kubernetes upgrades change component images without an OS replacement.

- Review the supported version matrix and release notes. Both upgrade targets accept newer patches in the same minor version only. Use a verified etcd snapshot, current config/secrets and workload backups, and a maintenance window. Upgrade Talos one node at a time using its Terraform key. For non-Image Factory installations, supply the compatible installer as `OS_IMAGE`. Kubernetes upgrade previews the changes before confirmation and upgrades the cluster. Both upgrade targets default to the public control plane API IP from Terraform, because the internal NLB is not reachable from the external admin machine. The endpoint must pass a TLS-verified readiness check. For a different reachable API URL, set `K8S_UPGRADE_ENDPOINT=https://host:port`. If TLS fails, use an approved reachable endpoint; never disable verification. Use a kubectl client within one minor version of the server.
- The commands check the inventory, API, node health and CNI rollouts before/after changes. Upgrading control-plane-1 may interrupt remote access. If an upgrade is interrupted, inspect the original operation and follow the official recovery procedure rather than running another change. Never bootstrap again.
- Upgrades change live versions, not the launch AMI or original EC2 user data. A local marker blocks further worker creation after an upgrade until the launch profile is reconciled through a reviewed migration. After manual upgrades or CA rotation, also reconcile the original launch configuration before adding nodes. Do not edit generated user data and blindly apply a replacement plan.
- Control plane scaling, minor-version upgrades and AMI/config migration need separate plans.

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

Historical main-branch observations in the AWS test lab on 2027-01-01. The Talos v1.14.8 to v1.14.9 test on this branch is pending. See [initial setup results](README.md#2-verify).

| Operation | Result |
| --- | --- |
| Certificate expiry and TLS verification | Passed. API and administrator certificates valid for about one year; CA about ten years. |
| Administrator kubeconfig renewal | Passed. New client certificate; CA and API certificate unchanged; both nodes Ready. |
| Worker scale-up | Passed. One control plane and one worker became one control plane and two workers; all Ready, existing nodes retained. |
| Worker scale-down | Operator confirmed completion back to one worker. Detailed output not supplied. |
| Kubernetes patch upgrade | Passed. Operator created the v1.36.7 test cluster, used a public API endpoint override, and reported both nodes Ready on v1.36.8 with Talos v1.15.0 unchanged. |
| Talos OS upgrade, CA rotation, recovery and IRSA | Not yet live-tested. |

The automatic upgrade endpoint selection is locally tested; the live Kubernetes test used the explicit endpoint override.
