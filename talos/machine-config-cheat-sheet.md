# Talos Machine Configuration Cheat Sheet

**Target:** Talos Linux v1.15 | Self-hosted Kubernetes on EC2 or bare metal

> Generate a complete machine configuration, preserve the cluster secrets, and use small patches. The snippets below are examples, not standalone configurations.

## 1. Mental model

```mermaid
flowchart LR
    A[talosctl gen secrets] --> B[talosctl gen config]
    B --> C[controlplane.yaml]
    B --> D[worker.yaml]
    B --> E[talosconfig]
    C --> F[Control plane]
    D --> G[Worker]
    E -->|mTLS API 50000| F
    F -->|API proxy| G
    F -->|Bootstrap| H[Kubernetes API 6443]
```

| File | Purpose | Sensitivity |
|---|---|---|
| secrets.yaml | Cluster trust material, signing keys, tokens | Secret |
| controlplane.yaml | Control plane OS and Kubernetes config; CA private keys | Secret |
| worker.yaml | Worker OS config and join credentials | Secret |
| talosconfig | Client CA, certificate, private key and endpoint | Secret |
| kubeconfig | Kubernetes access credentials | Secret |
| patches/*.yaml | Desired configuration changes | Secret if containing credentials |

### Boot and establish trust

```mermaid
flowchart TD
    A[Boot Talos image] --> B[Linux kernel and machined]
    B --> C[Initialize devices and network]
    C --> D{Machine config available?}
    D -->|Yes: EC2 user data| E[Load CA and configuration]
    D -->|No| F[Maintenance API with temporary certificate]
    F -->|Trusted provisioning| E
    E --> G[Authenticated API and role-specific services]
    G --> H{New cluster?}
    H -->|Yes| I[Bootstrap etcd once on one control plane]
    I --> J[Kubernetes API and workers ready]
    H -->|No| K[Join or rejoin existing cluster]
    K --> J
```

`machined` is the Talos system manager (PID 1). `apid` exposes the OS API; `trustd` helps workers establish trust; containerd and kubelet handle workloads. Control planes also run etcd and the Kubernetes control-plane static pods.

Before receiving configuration, a new machine does not know the cluster CA. Its maintenance API uses a self-signed TLS certificate and does not authenticate the administrator. After receiving the generated configuration, the node trusts the cluster CA and uses mutual TLS: the client verifies the server certificate and the server verifies the client certificate. Talos RBAC then limits the permitted API operations.

EC2 user data is configuration supplied when an instance is launched. Talos reads it through IMDS at `169.254.169.254/latest/user-data`. It is not a shell script on Talos. On Ubuntu, cloud-init commonly executes a shell script instead. Protect user data and the IAM permissions that can retrieve it. Base64 encoding is not encryption.

## 2. Generate and validate (AWS EC2)

Use a talosctl version matching the deployed Talos version. For this repository, use `bash talos/install.sh config` after the network/NLB stage (see [README](README.md)). The manual example below explains what happens; do not run both paths for the same cluster. Generate secrets **once per cluster**, not once per node.

```bash
umask 077
export CLUSTER_NAME=talos-lab
export K8S_ENDPOINT='https://k8s.example.com:6443' # replace with actual NLB DNS

export TARGET_K8S_VERSION=v1.37.4 # confirm release support matrix
export INSTALL_DISK='/dev/xvda'    # verify disk for your AMI and instance

talosctl gen secrets -o secrets.yaml

talosctl gen config "$CLUSTER_NAME" "$K8S_ENDPOINT" \
  --with-secrets secrets.yaml \
  --kubernetes-version "$TARGET_K8S_VERSION" \
  --install-disk "$INSTALL_DISK" \
  --with-docs=false \
  --with-examples=false \
  --output-dir ./generated

talosctl validate --mode cloud --config generated/controlplane.yaml
talosctl validate --mode cloud --config generated/worker.yaml
wc -c generated/{controlplane,worker}.yaml
```

Replace the example endpoint before running. EC2 user data has a 16 KiB raw size limit. Keep the generated configuration compact, verify its byte size, and use the correct Talos AMI.

```hcl
# In the EC2 control plane resource:
user_data = file("generated/controlplane.yaml")

# In the EC2 worker resource:
user_data = file("generated/worker.yaml")
```

On AWS, Talos discovers networking and the supplied configuration through IMDS. Restrict IMDS and IAM access; do not treat user data as a secret store. On bare metal, boot a Talos ISO/PXE asset and supply machine configuration through a trusted provisioning mechanism. Use validation mode metal for an applicable bare-metal config.

## 3. Core trust and node roles

Illustrative fragment of the mandatory base document. Do not replace generated values or create certificates by hand.

```yaml
version: v1alpha1
machine:
  type: controlplane   # or worker
  token: "<generated join token>"
  ca:
    crt: "<generated CA certificate>"
    key: "<generated CA private key; control plane only>"
  certSANs: []         # Talos API certificate extra names/IPs
```

| Setting | Meaning |
|---|---|
| machine.type | Determines which node services run |
| machine.token | Helps establish initial machine trust |
| machine.ca | Talos API certificate authority |
| machine.acceptedCAs | Additional trusted CAs, e.g. during rotation |
| machine.certSANs | Extra identities accepted for the Talos API server certificate |
| machine.features.rbac | Authorization for Talos API calls |

Keep one consistent trust bundle for every node in a cluster. Kubernetes has its own CA and credentials, distinct from the Talos API.

## 4. Common v1.15 configuration documents

These are individual patch examples. Talos supports multiple YAML documents separated by `---`. Apply node-specific settings only to the intended role or node.

### A. Cluster name and stable Kubernetes endpoint

```yaml
apiVersion: v1alpha1
kind: KubeClusterConfig
clusterName: talos-lab
endpoint: https://k8s.example.com:6443
```

Normally generated by `talosctl gen config`. Plan endpoint and certificate names before bootstrap. A load balancer DNS name is preferable for a multi-node cluster.

### B. Pod and Service CIDRs

```yaml
apiVersion: v1alpha1
kind: KubeNetworkConfig
dnsDomain: cluster.local
podSubnets:
  - 10.244.0.0/16
serviceSubnets:
  - 10.96.0.0/12
```

Choose non-overlapping VPC, Pod and Service ranges before bootstrap. Changing existing cluster CIDRs is not a routine patch.

### C. EC2 private node IP and time synchronization

```yaml
apiVersion: v1alpha1
kind: KubeNodeConfig
nodeIP:
  validSubnets:
    - 10.20.0.0/16
---
apiVersion: v1alpha1
kind: TimeSyncConfig
ntp:
  servers:
    - 169.254.169.123
```

The CIDR is an example only; use the actual VPC CIDR. The NTP address is AWS Time Sync. Accurate time matters for TLS and service account tokens.

### D. Node hostname and kubelet capacity (optional)

```yaml
apiVersion: v1alpha1
kind: HostnameConfig
hostname: worker-1
---
apiVersion: v1alpha1
kind: KubeletConfig
config:
  maxPods: 80
defaultRuntimeSeccompProfileEnabled: true
```

Use a unique hostname per node. Choose maxPods based on compute resources, CNI and IP capacity, not this example alone.

### E. Replace default Flannel with Cilium (new cluster)

```yaml
apiVersion: v1alpha1
kind: KubeFlannelCNIConfig
$patch: delete
```

This is a strategic merge patch, not a complete document to deploy by itself. Apply to the control-plane configuration during generation. The Make workflow does this when Cilium is explicitly selected with Kubernetes 1.36.x and installs Cilium before expecting Ready nodes. Do not delete Flannel on a running cluster without a tested migration plan.

### F. Private etcd network (control plane only)

```yaml
apiVersion: v1alpha1
kind: EtcdMemberConfig
advertisedSubnets:
  - 10.20.0.0/16
```

For existing clusters, validate connectivity and apply one control plane at a time. Changes can restart etcd.

## 5. Old fields vs v1.15 documents

| Older field | v1.15 document |
|---|---|
| machine.install | UnattendedInstallConfig |
| machine.network.hostname | HostnameConfig |
| machine.network.nameservers | ResolverConfig |
| machine.kubelet | KubeletConfig |
| machine.kubelet.nodeIP | KubeNodeConfig |
| cluster.controlPlane / cluster.clusterName | KubeClusterConfig |
| cluster.network | KubeNetworkConfig / KubeFlannelCNIConfig |
| cluster.apiServer | KubeAPIServerConfig (plus dedicated security docs) |
| cluster.etcd | EtcdMemberConfig and related etcd documents |
| cluster.serviceAccount | KubeServiceAccountConfig |
| cluster.allowSchedulingOnControlPlanes | KubeNodeConfig |
| cluster.extraManifests | KubeExternalManifestConfig |

Do not configure the same setting using both the old field and the replacement document. Check the official document map for the exact migration rules. EC2 AMIs already boot from disk; unattended install is primarily useful when booting from ephemeral ISO/PXE media.

## 6. Day-0 and day-2 commands

```bash
export TALOSCONFIG="$PWD/generated/talosconfig"
export CP_IP='<reachable-control-plane-ip>'
export NODE_IP='<target-node-ip>'

talosctl config endpoint "$CP_IP"
talosctl config node "$CP_IP"

# EC2 preconfigured at boot: authenticate with talosconfig.
talosctl -n "$CP_IP" version
talosctl -n "$CP_IP" bootstrap  # only once for a NEW cluster
talosctl -n "$CP_IP" kubeconfig ./kubeconfig
talosctl health
KUBECONFIG=./kubeconfig kubectl get nodes -o wide

# Diagnostic commands
talosctl -n "$NODE_IP" service
talosctl -n "$NODE_IP" logs kubelet
talosctl -n "$NODE_IP" logs apid
talosctl -n "$NODE_IP" dmesg

# Patch an existing configured node
talosctl -n "$NODE_IP" patch machineconfig --patch @patch.yaml

# Prepare a local configuration, then validate before using it
talosctl machineconfig patch generated/worker.yaml \
  --patch @patch.yaml -o worker-updated.yaml
talosctl validate --mode cloud --config worker-updated.yaml
```

Replace each angle-bracket placeholder before execution. For a fresh bare-metal maintenance-mode node, use `apply-config --insecure` only on a trusted provisioning network, ideally verifying the console-reported certificate fingerprint with `--cert-fingerprint`. Do not use this flag on configured nodes.

## 7. Upgrade lifecycle

| Operation | Example |
|---|---|
| Talos OS | `talosctl -n "$NODE_IP" upgrade --talos-version "$TARGET_TALOS_VERSION"` |
| OS rollback | `talosctl -n "$NODE_IP" rollback` |
| Kubernetes preview | `talosctl -n "$CP_IP" upgrade-k8s --to "$TARGET_K8S_VERSION" --dry-run` |
| Kubernetes upgrade | Remove --dry-run after reviewing checks and compatibility |

OS command above assumes a supported Image Factory installation path. Use the appropriate compatible installer image with --image when required. Review release notes, take verified etcd and application backups, test upgrades, and check health between nodes. OS rollback is separate from Kubernetes and application recovery. A single control plane or worker cannot guarantee zero downtime.

```mermaid
flowchart LR
    A[OS upgrade] --> B[Cordon and drain]
    B --> C[Install new OS image]
    C --> D[Reboot]
    D --> E{Boot succeeds?}
    E -->|Yes| F[Rejoin and uncordon]
    E -->|No| G[Previous boot image]
```

A Kubernetes upgrade pre-pulls component images, updates control-plane static pod definitions, updates kube-proxy and kubelet, then reconciles bootstrap manifests and waits for health. OS upgrades do not automatically upgrade Kubernetes.

## 8. Security and IRSA (optional AWS integration)

Talos API (50000) uses mutual TLS plus Talos RBAC. Kubernetes API (6443) has a separate trust and authorization domain.

```bash
talosctl config info
talosctl config new --roles=os:reader reader.talosconfig
```

| Talos role | Permission |
|---|---|
| os:admin | Full access |
| os:operator | Defined operational actions |
| os:reader | Limited diagnostics |
| os:etcd:backup | etcd snapshot access |

IRSA is a separate workload identity mechanism, not the authentication method for the Talos API. The initial installation has been validated in this repository; the IRSA procedure and upgrade/rollback examples have not been run against the lab. For self-hosted EC2 Kubernetes, the v1.15 mechanism includes:

1. Host an HTTPS OIDC discovery document and JWKS (public verification keys).
2. Create an IAM OIDC provider and an IAM role with restricted subject and audience.
3. Configure Kubernetes service account token issuer and signing key on the control plane.
4. Configure projected service account tokens and AWS SDK credentials (e.g. via the self-hosted Amazon EKS Pod Identity Webhook and its TLS setup).
5. Test a Pod using the intended service account, validate caller identity, and test allowed and denied AWS access.

```yaml
# Control plane patch shape only; obtain the signing key securely.
apiVersion: v1alpha1
kind: KubeServiceAccountConfig
issuer:
  issuerURL: https://oidc.example.com/talos-lab
  privateKey: |
    <PEM signing key>
```

```mermaid
flowchart LR
    A[Pod with service account] --> B[Projected signed JWT]
    B --> C[AWS STS AssumeRoleWithWebIdentity]
    D[OIDC discovery and public JWKS] -->|Verify issuer and token| C
    E[IAM role trust policy] -->|Check subject and audience| C
    C --> F[Temporary role credentials]
    F --> G[Allowed AWS API calls]
```

IAM trust conditions: exact namespace/service account subject `system:serviceaccount:<namespace>:<name>` and audience `sts.amazonaws.com`. Publish only public verification keys, never private keys. Plan signing-key rotation and avoid exposing node instance-role credentials to Pods. Changing an existing issuer/key requires a token migration plan.

### Before production

- Protect config files, Terraform state, EC2 user data and signing keys.
- Require IMDSv2; restrict node credentials and API ingress.
- Use scoped client certificates and short lifetimes.
- Encrypt storage, review Kubernetes encryption settings, plan HA and backups.
- Keep only non-secret patches in Git. Never commit generated credentials.

## References

- [Talos components](https://docs.siderolabs.com/talos/v1.15/learn-more/components)
- [Configuration overview](https://docs.siderolabs.com/talos/v1.15/reference/configuration/overview)
- [Configuration document map](https://docs.siderolabs.com/talos/v1.15/reference/configuration/document-map)
- [Patching](https://docs.siderolabs.com/talos/v1.15/configure-your-talos-cluster/system-configuration/patching)
- [CLI reference](https://docs.siderolabs.com/talos/v1.15/reference/cli)
- [AWS installation](https://docs.siderolabs.com/talos/v1.15/platform-specific-installations/cloud-platforms/aws)
- [Initial API trust](https://docs.siderolabs.com/talos/v1.15/configure-your-talos-cluster/system-configuration/insecure)
- [Talos security checklist](https://docs.siderolabs.com/talos/v1.15/security/talos-security-checklist)
- [IRSA with Talos](https://docs.siderolabs.com/talos/v1.15/security/iam-roles-for-service-accounts)
- [OS upgrade](https://docs.siderolabs.com/talos/v1.15/configure-your-talos-cluster/lifecycle-management/upgrading-talos)
- [Kubernetes upgrade](https://docs.siderolabs.com/kubernetes-guides/advanced-guides/upgrading-kubernetes)
- [AWS instance metadata and user data](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-instance-metadata.html)

Reference examples verified against documentation; not executed against a live cluster. Adapt patches to the exact generated config and installed versions.
