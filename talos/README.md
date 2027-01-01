# Talos on AWS

Follow the [Talos AWS installation guide](https://docs.siderolabs.com/talos/v1.15/platform-specific-installations/cloud-platforms/aws) using the [Talos Terraform overlay](terraform/). Machine configuration is supplied at EC2 launch through user data.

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

### Lifecycle boundaries

```mermaid
flowchart TD
    A["Terraform: infrastructure lifecycle"] --> B["VPC, compute, networking, storage"]
    C["talosctl: node and cluster lifecycle"] --> D["Machine config, bootstrap, upgrades, diagnostics"]
    E["kubectl / Argo CD: workload lifecycle"] --> F["Deploy, scale, reconcile applications"]
    B --> D --> F
```

- **Security:** Smaller host attack surface; machine secrets, API access and workload security still need protection.
- **Speed:** Fewer manual OS and Kubernetes installation steps.
- **Scale and reliability:** Repeatable node configurations reduce drift and manual errors.
- **Control:** The platform team retains ownership of the self-hosted cluster.
- **Cost:** Standardization may reduce operational overhead; infrastructure costs still depend on topology and usage.

The DC Bootstrap goal is to reuse the Talos lifecycle across EC2, bare metal, private cloud, edge and regional data centers. Infrastructure provisioning and machine configuration delivery vary by environment. Phase 1 validates only the AWS EC2 path; Argo CD, other environments and HA are future work.

**Trade-offs:** Host troubleshooting moves from SSH to the Talos API. Arbitrary host packages are not installed in the usual way; supported system extensions and custom images are available. The team still owns HA, etcd backups, disaster recovery, upgrades, access control and application security. Ubuntu with kubeadm remains a valid option when general-purpose host flexibility is required.

References: [Talos FAQs](https://docs.siderolabs.com/talos/v1.15/troubleshooting/faqs), [machine configuration](https://docs.siderolabs.com/talos/v1.15/configure-your-talos-cluster/system-configuration/editing-machine-configuration), [OS upgrades](https://docs.siderolabs.com/talos/v1.15/configure-your-talos-cluster/lifecycle-management/upgrading-talos).

## Prerequisites

AWS CLI, Terraform, curl, jq, talosctl v1.15.0 and kubectl v1.38.0. Use an AWS identity with required EC2 and ELB permissions.

Start with no live resources from the previous workflow. Destroy the old cluster using its original configuration and state before switching. Installation commands refuse plans with deletions or replacements.

## Step 1. Check tools and AMI

From the repository root:

```bash
bash talos/install.sh check
bash talos/install.sh ami
```

## Step 2. Set the deployment profile

For a fresh deployment, copy the new example to the local file. Do not reuse the old EICE profile.

```bash
cp talos/terraform/terraform.tfvars.example talos/terraform/terraform.tfvars
curl -4 -fsS https://ipconfig.io/
```

Edit the local trusted admin CIDR and verify the AMI. The initial lab uses one public control plane, one private worker, NAT and an internal API NLB. Use the installation script for the initial network-only plan. Do not set `provision_nodes = false` in local tfvars; that override is used only for the first stage. Normal plans expect nodes.

## Step 3. Provision network and API NLB

```bash
bash talos/install.sh network-plan
bash talos/install.sh network-apply
```

Review the plan before confirming. No EC2 nodes are created at this stage. The NLB DNS name is the stable API endpoint; the target group stays empty until the nodes are launched.

## Step 4. Generate machine configurations

```bash
bash talos/install.sh config
```

This creates fresh secrets and validates both machine configurations in `talos/.local/aws-userdata`. Set `TALOS_CONFIG_DIR` to a new directory for a later fresh cluster, and use that same value for all subsequent stages. If running Terraform directly with a custom path, also set `machine_config_dir` to that absolute path. Do not reuse old secrets or configs.

## Step 5. Provision Talos nodes

```bash
bash talos/install.sh plan
bash talos/install.sh apply
bash talos/install.sh output
```

Review the saved plan; it should create the EC2 nodes and control-plane target attachment. The shared module passes the generated machine configurations through EC2 user data. Workers boot with their configuration and need neither EICE nor a temporary TCP relay.

## Step 6. Verify and bootstrap

```bash
bash talos/install.sh verify
bash talos/install.sh bootstrap
```

The Talos API must already support authenticated requests after the user-data boot. Run bootstrap only once on the fresh control plane. Wait for Kubernetes to become ready.

## Step 7. Access and validate Kubernetes

```bash
bash talos/install.sh kubeconfig
export KUBECONFIG="$PWD/talos/.local/aws-userdata/kubeconfig"
kubectl get nodes -o wide
kubectl get pods -A
```

The kubeconfig step can be repeated: a new file is generated and its TLS/API access is verified before replacing the local kubeconfig. The private NLB DNS name remains the cluster API endpoint. The lab kubeconfig connects to the public control-plane IP from the trusted admin CIDR, while verifying the certificate against the NLB DNS name. No TLS verification is disabled. If using a custom config directory, use its kubeconfig path instead.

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

This validates the single-AZ lab, not production HA or workload performance.

## Cleanup

From the Talos Terraform root:

```bash
cd talos/terraform
terraform plan -destroy -var=provision_nodes=false -out=destroy.tfplan
terraform apply destroy.tfplan
terraform state list
```

Review the destroy plan. This removes the cluster and its root disks. Use a new configuration directory for a new cluster.

Never commit machine configs, secrets, user data, state, plans or kubeconfig. Protect EC2 user-data access and Terraform storage. This single-AZ lab keeps fixed workers and does not enable KubeSpan or an Auto Scaling Group; those are separate production enhancements.
