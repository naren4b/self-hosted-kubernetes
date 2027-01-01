# Day 2 operations

Day 2 starts after Kubernetes is installed and healthy. This runbook covers infrastructure, Talos and Kubernetes, not application delivery.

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
talosctl -n "$CP_IP" health
kubectl get nodes -o wide
kubectl get pods -A
kubectl get --raw='/readyz'
talosctl -n "$CP_IP" etcd members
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

### Renew client access

Use a valid os:admin credential. Set OPS_DIR to a new protected directory outside Git (inside talos/.local is suitable). Retain a working admin credential until the new one is tested.

```bash
mkdir -m 700 -p "$OPS_DIR"
talosctl -n "$CP_IP" config new "$OPS_DIR/talosconfig-new" \
  --roles os:admin --crt-ttl 720h
talosctl --talosconfig "$OPS_DIR/talosconfig-new" \
  --endpoints "$TALOS_ENDPOINT" -n "$CP_IP" version

# Regenerate the lab kubeconfig while preserving NLB TLS hostname verification.
bash talos/install.sh kubeconfig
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

The command covers the whole cluster. If discovery is disabled, specify all control plane and worker IPs explicitly. Only after review and approval, follow the [CA rotation procedure](https://docs.siderolabs.com/talos/v1.15/security/ca-rotation) to execute with --dry-run=false. Write the new talosconfig to a protected new path using --output, test it and replace the active client file before any subsequent operation. Refresh other clients, run the lab kubeconfig step after Kubernetes CA rotation, and restart affected API clients as required.

Update the protected secrets bundle from the current machine configs using the official procedure. Refresh the desired machine configs for future EC2 user data, preserving cluster identity and node-specific settings. Review Terraform plans for replacement before applying anything; do not recreate instances just to rotate a CA. Kubernetes and etcd CA rotation can interrupt the single-control-plane lab. Kubernetes aggregator CA is a separate trust domain.

### IRSA / OIDC signing keys (optional)

This is not TLS CA rotation. Generate a new key pair in a separate protected directory. Publish old and new public keys in the [common AWS workload identity Terraform stack](../platform/aws-workload-identity/) JWKS and configure all Kubernetes API servers to accept both (Talos `KubeServiceAccountConfig.accepted.publicKeys`). Verify publication and allow for STS caching before switching `issuer.privateKey` on all control planes. Retain the old verification key until old tokens expire and clients refresh; then remove it from both places. Verify fresh tokens, expected IAM permissions and denied access throughout. Keep the issuer URL and IAM role trust unchanged. For compromise, use an incident-specific revocation plan. Updating Secrets Manager alone does not change the cluster signing key.

## 4. Upgrade and scale

- Review the supported version matrix and release notes. Back up data and test OS and Kubernetes upgrades separately. See the [upgrade commands](machine-config-cheat-sheet.md#7-upgrade-lifecycle).
- Maintain etcd quorum and check health between node operations. Cordon and drain workers before removal, respecting workload availability and storage constraints.
- Add nodes with the current cluster secrets and desired configs; review the Terraform plan first. Do not bootstrap etcd again on an existing cluster.
- Coordinate control plane removal and replacement with etcd membership and NLB targets. A production HA design normally uses three control planes across failure domains. Terraform alone does not manage Kubernetes or etcd membership.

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

**Validation:** Phase 1 installation was validated. Day 2 commands are documented from official guidance; certificate rotation, upgrades, scaling, recovery and IRSA have not been tested in the live lab. No infrastructure changes are made by this documentation.
