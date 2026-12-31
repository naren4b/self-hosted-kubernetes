# Talos on AWS

Follow the [Talos AWS installation guide](https://docs.siderolabs.com/talos/v1.15/platform-specific-installations/cloud-platforms/aws) using the [Talos Terraform overlay](terraform/). Machine configuration is supplied at EC2 launch through user data.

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
