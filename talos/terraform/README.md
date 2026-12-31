# Talos on AWS: Phase 1 infrastructure

The shared [Terraform root](../../terraform/) owns AWS infrastructure. Only the Talos deployment inputs and cost information live here.

## Architecture

```mermaid
flowchart TD
    A[Admin workstation] -->|50000 and 6443| CP
    subgraph VPC[VPC 10.80.0.0/16 - Single AZ]
        subgraph PUB[Public subnet 10.80.0.0/20]
            CP[Talos control plane]
            NAT[NAT Gateway]
        end
        subgraph PRIV[Private subnet 10.80.128.0/20]
            W[Talos worker]
        end
        CP <-->|Private network| W
        W --> NAT
    end
    CP --> IGW[Internet Gateway]
    NAT --> IGW
```

One public control plane, one private worker, encrypted EBS, IMDSv2 and no API NLB. This is not HA.

## Inputs and cost

- [terraform.tfvars.example](terraform.tfvars.example): copy or move your local deployment inputs here as `terraform.tfvars`.
- [cost.md](cost.md): Mumbai pricing estimate and cost structure.
- [install.sh](../install.sh): step-by-step commands. Run from the repository root using the [Talos setup guide](../README.md).

Existing users: move the current local tfvars here, keeping the same common Terraform root, backend and workspace. Do not move or recreate state.

## Step 2: AMI

Official stable Talos v1.15.0, Mumbai, AMD64: `ami-03869bcde1c97e61e`, root device `/dev/xvda`. Run the AMI lookup again if changing region or release.

## Step 3: Terraform plan

The original single-control-plane plan contained 21 additions. Adding a private worker and NAT added 4 resources (EC2, Elastic IP, NAT Gateway and private route), with no changes or destroys.

## Step 4: Provision

Both applies completed, with 25 total resource additions reported. One public control plane and one private worker were confirmed by the Terraform node inventory. The control plane is configured and ready. The private worker join is pending.

## Security and future HA

- TCP 50000 (Talos) and TCP 6443 (Kubernetes API) are restricted to the trusted admin CIDR. No SSH for Talos.
- Cluster security groups permit internal node traffic.
- NAT handles outbound connectivity. Private worker bootstrap still needs an approved VPC-connected management path.
- Phase 2 needs coordinated etcd membership and API endpoint changes; increasing node count alone is not HA.

References: [Talos AWS guide](https://docs.siderolabs.com/talos/v1.15/platform-specific-installations/cloud-platforms/aws), [Sidero Labs Terraform example](https://github.com/siderolabs/contrib/tree/main/examples/terraform/aws).
