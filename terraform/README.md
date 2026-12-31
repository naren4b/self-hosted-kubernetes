# Shared AWS Terraform module

This directory is a reusable Terraform module, not a deployment root.

```mermaid
flowchart TD
  U[ubuntu/terraform] --> M[terraform module]
  T[talos/terraform] --> M
  M --> N[VPC, subnets, NAT, security groups]
  M --> C[EC2, EBS, optional API NLB]
```

| File | Responsibility |
| --- | --- |
| network.tf | VPC, subnets, routes and NAT |
| security.tf | Security groups and generic management ports |
| compute.tf | Control plane and worker EC2 instances, encrypted EBS and IMDSv2 |
| load-balancer.tf | Optional internal Kubernetes API NLB |
| variables.tf | Generic infrastructure inputs and validation |
| outputs.tf | Private endpoint, node inventory and network IDs |

Choose an overlay: [Ubuntu](../ubuntu/terraform/) or [Talos](../talos/terraform/). Each owns its provider configuration, tfvars and Terraform state.

| Profile | Control plane | Workers | AZs | NAT | API |
| --- | ---: | ---: | ---: | --- | --- |
| Development | 1 | 1 | 1 | Single if private workers | Direct |
| HA testing | 3 | 3 | 3 | Single | Internal NLB |
| Production target | 3 | Configurable | 3 | Per AZ | Internal NLB |

Use non-overlapping network ranges and separate state per cluster. NAT enables outbound access, not inbound management. A single NAT or control plane is not HA. Node-to-node communication and node egress remain unrestricted by port.

Do not run plan, apply or destroy here. Existing users must destroy the old deployment using its original configuration and state, or plan a separate state migration before switching to overlays. Do not copy the old state into an overlay.
