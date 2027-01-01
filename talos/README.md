# Talos on AWS

Follow the [Talos AWS installation guide](https://docs.siderolabs.com/talos/v1.15/platform-specific-installations/cloud-platforms/aws) using the [Talos Terraform overlay](terraform/). Machine configuration is supplied at EC2 launch through user data.

## Prerequisites

Run commands from the repository root.

### Required tools and access

- Git, Make, Terraform (1.5 or later, below 2.0), AWS CLI, curl and jq.
- talosctl v1.15.0, kubectl v1.38.0; Helm 4 only for the optional Cilium profile.
- Configured AWS credentials with the required EC2 and ELB permissions. Verify the intended AWS account, region and Terraform workspace.

```bash
make -C talos check
make -C talos ami
```

### Deployment profile

```bash
cp -n talos/terraform/terraform.tfvars.example talos/terraform/terraform.tfvars
curl -4 -fsS https://ipconfig.io/
```

Edit `talos/terraform/terraform.tfvars`: verify the region-specific AMI, set your trusted admin IPv4 CIDR, and choose node counts, instance types and disk sizes. The default lab has one public control plane, one private worker, NAT and an internal API NLB. Do not set `provision_nodes = false` in tfvars.

### Kubernetes and CNI

New clusters default to Kubernetes v1.38.0 and Flannel with kube-proxy. Cilium v1.20.6 is not listed as tested with this release's Kubernetes minor version. To use Cilium on a fresh cluster, explicitly set both `KUBERNETES_VERSION=1.36.8` and `TALOS_CNI=cilium` before Step 1. The CNI selection is saved with the machine configuration; existing Flannel clusters are not migrated. Cilium 1.20.6 lists Kubernetes 1.36 among its tested versions. `KUBERNETES_VERSION` accepts a version without the `v` prefix (for example, `1.36.8`).

### Clean starting environment (before every create)

- For a new cluster, use separate Terraform state. For a repeat deployment, confirm the previous cluster was destroyed and its selected state has no tracked resources.
- The selected machine configuration directory must not exist. The default is `talos/.local/aws-userdata`. For a custom directory, use an absolute `TALOS_CONFIG_DIR` consistently for the entire lifecycle.
- If the previous deployment still exists, do not recreate it. Complete [destroy and cleanup](#destroy-and-cleanup) only when the intended cluster may be removed.

```bash
# For a previously initialized deployment, expect no tracked resources.
terraform -chdir=talos/terraform state list

# Expect success (exit code 0) with no output.
test ! -e "${TALOS_CONFIG_DIR:-$PWD/talos/.local/aws-userdata}"
```

A genuinely new deployment may not have Terraform state yet; distinguish this from an unreadable or incorrect state. An empty state is not proof that resources in another state or AWS account are gone. Never delete configurations to bypass the check.

After the prerequisites are satisfied, run either the two steps below or the combined shortcut `make -C talos create` (not both). For repeat deployments, keep the same reviewed tfvars and complete destroy and cleanup between cycles.

## Step 1. Terraform

```bash
make -C talos terraform
```

Provisions the network and API load balancer, generates Talos machine configurations using the stable endpoint, then provisions EC2 nodes with their configurations through user data. If Cilium is explicitly selected, the installer removes the Flannel configuration from the control plane before launch. Review and approve both saved Terraform plans. No deletion or replacement is allowed in this installation workflow. Step 1 checks its machine configurations and control-plane outputs before reporting success.

## Step 2. Talos bootstrap

EC2 user data configures Talos OS automatically, but does not initialize etcd for a new cluster. The bootstrap command is still required once.

```mermaid
flowchart TD
    A[Talos OS boots] --> B{Machine configuration available?}
    B -->|No| C[Maintenance mode]
    C --> D[Receive configuration]
    B -->|Yes| E[Configured mode]
    D --> E
    E --> F[Start required node services]
    F --> G{New cluster?}
    G -->|Yes| H[talosctl bootstrap on one control plane]
    H --> I[Initialize etcd]
    I --> J[Kubernetes operational]
    G -->|No| K[Join or rejoin existing cluster]
    K --> J
```

```bash
make -C talos bootstrap
```

Checks the required local machine configurations, matching API endpoint, Terraform control-plane outputs and tools before any readiness retries. If a prerequisite is missing, it stops immediately. It verifies authenticated Talos API access and asks for confirmation to bootstrap etcd once. After a fresh bootstrap, it waits 30 seconds before attempting Kubernetes API access with bounded retries. Once the API is ready, it installs Cilium using the pinned Helm chart (if selected in Step 1). It then checks all expected node private IPs from Terraform state against Kubernetes Ready nodes (up to 60 checks, 10 seconds between checks). Success requires every expected node to be Ready. For Cilium, the Cilium agent, operator, Hubble Relay and CoreDNS rollouts must also succeed. It then displays nodes and system pods. If readiness times out, rerun the bootstrap target with the same configuration to resume checks without reinitializing etcd. For the default lab:

```bash
export KUBECONFIG="$PWD/talos/.local/aws-userdata/kubeconfig"
kubectl get nodes -o wide
```

Kubeconfig uses the public control-plane IP while verifying the certificate against the internal NLB DNS name. Use the corresponding kubeconfig path for a custom `TALOS_CONFIG_DIR`.

If provisioning stops partway, inspect Terraform state and resume the appropriate existing subcommand (`network-plan`, `network-apply`, `config`, `plan`, `apply`, `output`). Do not generate new cluster secrets or destroy existing nodes to retry. If bootstrap succeeded but Kubernetes access failed, rerun `make -C talos bootstrap` with the same configuration directory; the local bootstrap marker prevents a second bootstrap. If the bootstrap result is uncertain, verify etcd state before retrying.

<details>
<summary>Manual stages, configuration details and troubleshooting</summary>

**Check tools and AMI**

From the repository root:

```bash
bash talos/install.sh check
bash talos/install.sh ami
```

**Set the deployment profile**

For a fresh deployment, copy the new example to the local file. Do not reuse the old EICE profile.

```bash
cp talos/terraform/terraform.tfvars.example talos/terraform/terraform.tfvars
curl -4 -fsS https://ipconfig.io/
```

Edit the local trusted admin CIDR and verify the AMI. The initial lab uses one public control plane, one private worker, NAT and an internal API NLB. Use the installation script for the initial network-only plan. Do not set `provision_nodes = false` in local tfvars; that override is used only for the first stage. Normal plans expect nodes.

**Provision network and API NLB**

```bash
bash talos/install.sh network-plan
bash talos/install.sh network-apply
```

Review the plan before confirming. No EC2 nodes are created at this stage. The NLB DNS name is the stable API endpoint; the target group stays empty until the nodes are launched.

**Generate machine configurations**

```bash
bash talos/install.sh config
```

This creates fresh secrets and validates both machine configurations in `talos/.local/aws-userdata`. Set `TALOS_CONFIG_DIR` to a new directory for a later fresh cluster, and use that same value for all subsequent stages. If running Terraform directly with a custom path, also set `machine_config_dir` to that absolute path. Do not reuse old secrets or configs.

**Provision Talos nodes**

```bash
bash talos/install.sh plan
bash talos/install.sh apply
bash talos/install.sh output
```

Review the saved plan; it should create the EC2 nodes and control-plane target attachment. The shared module passes the generated machine configurations through EC2 user data. Workers boot with their configuration and need neither EICE nor a temporary TCP relay.

**Verify and bootstrap**

```bash
bash talos/install.sh verify
bash talos/install.sh bootstrap
```

The Talos API must already support authenticated requests after the user-data boot. Run bootstrap only once on the fresh control plane. Wait for Kubernetes to become ready.

**Access and validate Kubernetes**

```bash
bash talos/install.sh kubeconfig
export KUBECONFIG="$PWD/talos/.local/aws-userdata/kubeconfig"
kubectl get nodes -o wide
kubectl get pods -A
```

For the Cilium profile, complete the installation and readiness checks with `make -C talos bootstrap` after the manual bootstrap. The bootstrap marker prevents a second etcd initialization.

The kubeconfig step can be repeated: a new file is generated and its TLS/API access is verified before replacing the local kubeconfig. The private NLB DNS name remains the cluster API endpoint. The lab kubeconfig connects to the public control-plane IP from the trusted admin CIDR, while verifying the certificate against the NLB DNS name. No TLS verification is disabled. If using a custom config directory, use its kubeconfig path instead.

</details>

### Verify Cilium

```bash
kubectl -n kube-system get daemonsets cilium kube-proxy
kubectl -n kube-system get deployments cilium-operator hubble-relay coredns
kubectl get pods -A
```

Flannel must be absent for the Cilium profile. See the [common Cilium installer and values](../platform/cilium/) and [Talos-specific values](patches/cilium-values.yaml). Run cross-node connectivity and DNS tests before deploying applications. The new profile is not yet validated on AWS.

## Why Talos?

Talos extends the declarative Kubernetes model to the operating system. A node is managed through a machine configuration and an authenticated API rather than through SSH sessions and package installation.

```mermaid
flowchart TD
    subgraph A["Ubuntu + kubeadm"]
        A1[General-purpose Linux] --> A2[Configure OS]
        A2 --> A3[Install container runtime]
        A3 --> A4[Install Kubernetes packages]
        A4 --> A5[kubeadm init or join]
    end
    subgraph B["Talos + talosctl"]
        B1[Talos image] --> B2[Supply machine configuration]
        B2 --> B3[Bootstrap the control plane once]
        B2 --> B4[Workers join the cluster]
    end
```

| Feature | Ubuntu + kubeadm | Talos + talosctl |
| --- | --- | --- |
| OS | General-purpose Linux | Kubernetes-specific Linux |
| Node administration | SSH, shell, automation | Authenticated API |
| Configuration | Scripts, Ansible, configuration files | Declarative machine configuration |
| OS filesystem | Mutable by default | Immutable system image |
| Container runtime | Installed separately | Integrated containerd |
| Security | Host hardening and access controls | Minimal OS, no interactive shell or SSH |
| Configuration drift | Managed with configuration tools | Reduced by image and configuration model |
| OS upgrades | Typically package-based | Image-based |
| Kubernetes lifecycle | kubeadm and supporting tools | talosctl |
| Troubleshooting | Linux commands | Talos API and diagnostics |

### Installation and initial trust

```mermaid
flowchart LR
    A[Terraform network and API NLB] --> B[talosctl generate CA and machine configs]
    B --> C[EC2 user data]
    C --> D[Talos boots and reads IMDS]
    D --> E[Authenticated Talos API 50000]
    E --> F[Bootstrap etcd once]
    F --> G[Kubernetes API 6443]
```

Terraform provisions the VMs and network. The Talos AMI boots Linux and `machined` (PID 1). The OS retrieves its initial configuration from EC2 user data via the Instance Metadata Service (IMDS). It starts the required OS and Kubernetes services according to the node role.

- **Trust:** `talosctl` generates the CA and credentials on the administrator machine before the VMs exist. Both client and server authenticate with mutual TLS (mTLS) after configuration.
- **Without configuration:** A fresh node exposes a limited maintenance API with a temporary self-signed certificate. Initial API configuration requires `--insecure` and a trusted provisioning network; verify the console certificate fingerprint. Do not expose this mode publicly.
- **With EC2 user data:** Nodes load the generated configuration at boot without needing an unauthenticated remote configuration request, provided delivery succeeds. The private worker needs no public IP, SSH or bastion for this setup.

### Lifecycle and upgrade

| Operation | Tool |
| --- | --- |
| Infrastructure | Terraform |
| OS install and configuration | Talos AMI, machine config, talosctl |
| OS upgrade and rollback | `talosctl upgrade`, `talosctl rollback` |
| Kubernetes upgrade | `talosctl upgrade-k8s` |
| Kubernetes verification | kubectl, talosctl |

OS upgrades replace the versioned OS image and retain configuration, using the previous boot image for rollback. Kubernetes component upgrades are separate. Back up cluster and application data and upgrade nodes in sequence. The Phase 1 single-control-plane and single-worker topology cannot guarantee zero downtime.

### Security and architecture fit

Talos reduces host attack surface through an immutable system image, no SSH or interactive shell, and a role-controlled API. Protect certificate keys, generated machine configs, EC2 user data, Terraform state and management endpoints. User data is not a secrets store.

Talos fits self-hosted platforms that need repeatable installation, security and consistent lifecycle management across cloud, bare metal and edge. Use a managed Kubernetes service when the team wants to delegate control-plane operations, or a general-purpose OS when host software flexibility is required. HA, backups, upgrades, disaster recovery and workload security remain the platform team's responsibility.

### AWS workload identity (IRSA)

IRSA (IAM Roles for Service Accounts) is separate from Talos API authentication. A self-hosted Kubernetes cluster can use an OIDC issuer, public verification keys, an IAM OIDC provider and restricted IAM role trust to exchange service account tokens for temporary AWS credentials via STS. This avoids embedding static AWS keys in workloads.

Phase 1 validated installation on EC2. OS upgrades, rollback, IRSA, HA and other deployment environments are documented capabilities or future validation, not tested results.

See the [machine configuration cheat sheet](machine-config-cheat-sheet.md) for the boot and trust flows, patch examples, upgrade commands, RBAC and IRSA design. Official references: [Talos API security](https://docs.siderolabs.com/talos/v1.15/configure-your-talos-cluster/system-configuration/insecure), [OS upgrades](https://docs.siderolabs.com/talos/v1.15/configure-your-talos-cluster/lifecycle-management/upgrading-talos), [Kubernetes upgrades](https://docs.siderolabs.com/kubernetes-guides/advanced-guides/upgrading-kubernetes), [IRSA with Talos](https://docs.siderolabs.com/talos/v1.15/security/iam-roles-for-service-accounts), [AWS metadata and user data](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-instance-metadata.html).

## Phase 1 validation (2026-12-31)

| Check | Observed result |
| --- | --- |
| Network and NLB plan/apply | 32 resources added |
| EC2 and NLB attachment plan/apply | 3 resources added |
| Talos version | v1.15.0, both nodes authenticated |
| Machine configuration | Both nodes booted from EC2 user data |
| etcd | One healthy control-plane member |
| Kubernetes version | v1.38.0 |
| Kubernetes API | readyz passed |
| Node status | 1 control plane and 1 private worker Ready |
| System pods | CoreDNS, Flannel, kube-proxy and control-plane pods Running |
| Talos health command | etcd, API, memory, disks, diagnostics, kubelet and boot-sequence checks passed; final Kubernetes-report check still pending in the captured output |

The initial EICE attempt failed because AWS rejected TCP 50000. A temporary relay pod was explored but is not part of the final design. The official user-data approach joined the private worker without either workaround.

This validates the single-AZ lab, not production HA or workload performance. On 2027-01-01, the owner also observed all eight nodes Ready (three control planes and five private workers) with v1.38.0 and Flannel; several Flannel pods were still initializing at the captured instant. This release profile and the optional v1.36.8/Cilium profile require a new live validation.

## Day 2 operations

See the [Day 2 operations runbook](day2-operations.md) for health checks, certificate and signing-key rotation, upgrades, scaling, backups and recovery.

## Destroy and cleanup

From the repository root, using the original Terraform workspace, tfvars and `TALOS_CONFIG_DIR`:

```bash
make -C talos destroy
make -C talos cleanup
```

- Destroy checks the selected Terraform workspace and, if present, the saved machine-config endpoint, then displays a Terraform destroy plan. Type `destroy` only after review. It removes the selected cluster and its root disks, then checks Terraform state.
- Cleanup requires readable, empty Terraform state and a separate `cleanup` confirmation. Verify AWS resources are gone and preserve any required backups first. It removes only known generated configuration files in the selected directory under `talos/.local/` and the three saved plans. It retains Terraform state, tfvars, other configuration directories and any additional files in the selected directory. For custom paths outside `talos/.local/`, clean up the generated files manually.

Unset expired access credentials in your shell:

```bash
unset TALOSCONFIG KUBECONFIG
```

<details>
<summary>Manual Terraform destroy (alternative)</summary>

From the Talos Terraform root, with the original state and profile:

```bash
cd talos/terraform
terraform plan -destroy -var=provision_nodes=false -out=destroy.tfplan
# Review the plan and approve before applying.
terraform apply destroy.tfplan
terraform state list
```

</details>

## Repeat the lifecycle

After both commands succeed and the selected configuration directory is removed, a fresh cluster can use the same deployment profile and state. The installer generates fresh secrets and bootstrap information for each new cluster.

```bash
make -C talos create
```

This is a shortcut for `make terraform` followed by `make bootstrap`. The two separate targets remain available and the same review and bootstrap prompts apply. Keep the original configuration directory selected until cleanup finishes. If additional files prevent directory removal, preserve them elsewhere or choose a new configuration directory.

Never commit machine configs, secrets, user data, state, plans or kubeconfig. Protect EC2 user-data access and Terraform storage. This single-AZ lab keeps fixed workers and does not enable KubeSpan or an Auto Scaling Group; those are separate production enhancements.
