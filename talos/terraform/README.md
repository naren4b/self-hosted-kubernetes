# Talos on AWS: Phase 1 infrastructure

This is the Talos deployment root. It calls the shared [Terraform module](../../terraform/) and owns Talos-specific inputs, provider tags, outputs and state.

## Architecture

```mermaid
flowchart TD
    A[Admin workstation] -->|50000 and 6443| CP
    A -->|IAM tunnel| EICE
    subgraph VPC[VPC 10.80.0.0/16 - Single AZ]
        subgraph PUB[Public subnet 10.80.0.0/20]
            CP[Talos control plane]
            NAT[NAT Gateway]
        end
        subgraph PRIV[Private subnet 10.80.128.0/20]
            EICE[Optional EICE]
            W[Talos worker]
            EICE -->|TCP 50000| W
        end
        CP <-->|Private network| W
        W --> NAT
    end
    CP --> IGW[Internet Gateway]
    NAT --> IGW
```

One public control plane, one private worker, encrypted EBS, IMDSv2 and no API NLB. This is not HA.

## Inputs and cost

- [terraform.tfvars.example](terraform.tfvars.example): copy the example as `terraform.tfvars`.
- [cost.md](cost.md): Mumbai pricing estimate and cost structure.
- [install.sh](../install.sh): step-by-step commands. Run from the repository root using the [Talos setup guide](../README.md).

Use a fresh local state or a dedicated backend. Do not copy state from the old common root. For an existing live deployment, plan state migration or destroy it with the old configuration before switching.

## Step 2: AMI

Official stable Talos v1.15.0, Mumbai, AMD64: `ami-03869bcde1c97e61e`, root device `/dev/xvda`. Run the AMI lookup again if changing region or release.

## Step 3: Terraform plan

The original single-control-plane plan contained 21 additions. Adding a private worker and NAT added 4 resources (EC2, Elastic IP, NAT Gateway and private route), with no changes or destroys.

## Step 4: Provision

The previous Phase 1 deployment had 25 resources and a healthy control plane. All 25 resources have now been destroyed. The fresh overlay plan reported 25 additions, and the deployed control-plane and private worker inventory was confirmed.

## Security and future HA

- TCP 50000 (Talos) and TCP 6443 (Kubernetes API) are restricted to the trusted admin CIDR. No SSH for Talos.
- Cluster security groups permit internal node traffic.
- NAT handles outbound connectivity. Optional EICE provides private worker management on TCP 50000. It has no separate hourly fee in the same AZ.
- Phase 2 needs coordinated etcd membership and API endpoint changes; increasing node count alone is not HA.

References: [Talos AWS guide](https://docs.siderolabs.com/talos/v1.15/platform-specific-installations/cloud-platforms/aws), [Sidero Labs Terraform example](https://github.com/siderolabs/contrib/tree/main/examples/terraform/aws).
