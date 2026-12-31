# Talos on AWS: Phase 1 infrastructure

Use the shared [Terraform root](../../terraform/) for one Talos EC2 instance in one availability zone. This directory contains documentation only. Do not run Terraform here.

Prerequisite: complete Step 1 (AWS CLI, Terraform, talosctl v1.15.0, kubectl v1.38.0, curl and jq) and check AWS authentication.

## Architecture

```mermaid
flowchart TD
    A[Admin workstation] -->|TCP 50000 and 6443| SG[Security group]
    subgraph VPC[Dedicated VPC 10.80.0.0/16 - One AZ]
        IGW[Internet gateway] --> PUB[Public subnet 10.80.0.0/20]
        PUB --> SG
        SG --> EC2[Talos EC2 - Control plane and workloads]
        EC2 --> EBS[Encrypted gp3 EBS]
        PRIV[Private subnet 10.80.128.0/20 - Unused]
    end
```

No NAT gateway or Network Load Balancer (NLB). This is a single-node test cluster, not HA.

## Step 2: Find the stable Talos AMI

```bash
export AWS_REGION=ap-south-1
export TALOS_VERSION=v1.15.0

aws ec2 describe-images \
  --region "$AWS_REGION" \
  --owners 540036508848 \
  --filters \
    "Name=name,Values=talos-${TALOS_VERSION}-${AWS_REGION}-amd64" \
    "Name=architecture,Values=x86_64" \
    "Name=state,Values=available" \
  --query 'Images[].{AMI:ImageId,Name:Name,Architecture:Architecture,RootDevice:RootDeviceName}' \
  --output table
```

Select the exact stable release, not an alpha, beta or release candidate.

| Field | Verified value |
| --- | --- |
| Region | ap-south-1 |
| AMI | ami-03869bcde1c97e61e |
| Name | talos-v1.15.0-ap-south-1-amd64 |
| Architecture | x86_64 |
| Root device | /dev/xvda |

The AMI ID is specific to this region and release. Repeat the lookup for a different region or release.

## Step 3: Configure and plan Terraform

From anywhere inside the cloned repository, use the common root:

```bash
cd "$(git rev-parse --show-toplevel)/terraform"
ls *.tf
```

Use a separate working directory and state for each cluster. Do not overwrite another cluster's existing tfvars or state.

Create a local `terraform.tfvars`:

```hcl
cluster_name                = "talos-lab"
region                      = "ap-south-1"
node_os                     = "talos"
ami_id                      = "ami-03869bcde1c97e61e"

az_count                    = 1
control_plane_count         = 1
control_plane_instance_type = "t3.large"
control_plane_disk_size     = 50
worker_count                = 0

vpc_cidr                    = "10.80.0.0/16"
enable_public_ip            = true
nat_gateway_mode            = "none"
enable_api_nlb              = false
metadata_hop_limit          = 1

admin_cidr                  = "YOUR_PUBLIC_IP/32"
```

Get your public IPv4 address and replace the placeholder with your trusted admin IP followed by /32.

```bash
curl -4 -fsS https://ipconfig.io/
```

```bash
terraform init
terraform fmt
terraform validate
terraform plan -out=talos.tfplan
```

Observed plan for Phase 1:

```text
Plan: 21 to add, 0 to change, 0 to destroy.
```

If a new deployment reports no changes, check the working directory, provider configuration and Terraform state. The common root must contain the actual .tf files.

## Step 4: Provision and verify infrastructure

Review the saved plan first. Confirm one EC2 instance, the correct AMI, encrypted EBS, restricted access and no NAT gateway or NLB.

```bash
terraform show talos.tfplan
```

After reviewing and approving the plan and AWS costs:

```bash
terraform apply talos.tfplan
terraform output
terraform output -json nodes | jq
terraform output -raw kubernetes_api_endpoint
```

Keep the public and private node IPs for the next step. The Kubernetes API output uses the private IP when no NLB is configured. Remote clients need an approved access path and valid TLS configuration.

Do not commit tfvars, state, plans or generated credentials. The EC2 instance, EBS and public IPv4 incur charges. Live provisioning and verification are pending.

## Common Terraform files

| File | Responsibility |
| --- | --- |
| provider.tf | AWS provider, region and default tags |
| variables.tf | Input definitions, defaults and validation |
| terraform.tfvars | Local deployment values |
| network.tf | VPC, subnets, routes, Internet Gateway and optional NAT |
| security.tf | Security groups |
| compute.tf | EC2, AMI, encrypted EBS and IMDSv2 |
| load-balancer.tf | Optional internal Kubernetes API NLB |
| outputs.tf | Node inventory and API endpoint |

### Security boundaries

| Port | Purpose | Source |
| --- | --- | --- |
| TCP 50000 | Talos API | Trusted admin IP |
| TCP 6443 | Kubernetes API | Trusted admin IP |
| TCP 22 | SSH | Not opened for Talos |
| All | Internal node communication | Cluster security groups |

### Future HA profile

| Variable | Phase 1 | Future HA |
| --- | --- | --- |
| az_count | 1 | 3 |
| control_plane_count | 1 | 3 |
| worker_count | 0 | Configurable |
| enable_public_ip | true | false |
| nat_gateway_mode | none | per_az |
| enable_api_nlb | false | true |

Phase 2 needs coordinated etcd membership and API endpoint changes, not just a Terraform node count change.

**Boundary:** Terraform provisions the infrastructure and boots the Talos AMI. Talos machine configuration, Kubernetes bootstrap and cluster validation are separate steps.

## References

- [Talos AWS guide](https://docs.siderolabs.com/talos/v1.15/platform-specific-installations/cloud-platforms/aws)
- [Sidero Labs Terraform example](https://github.com/siderolabs/contrib/tree/main/examples/terraform/aws)
