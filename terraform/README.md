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
| instance-connect.tf | Optional IAM-authorized worker management endpoint |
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

## Optional worker management

Enable EICE only for an OS with SSH or RDP. AWS rejected custom port 50000 in the Talos lab; the module accepts ports 22 and 3389 only. The endpoint is placed in the first private subnet and can reach only the worker security group on that port. No inbound rule is needed on the endpoint. It is not a replacement for NAT.

The operator requires `ec2-instance-connect:OpenTunnel` scoped to the endpoint ARN, preferably with `ec2-instance-connect:remotePort` and `ec2-instance-connect:privateIpAddress` conditions. The provisioning identity needs endpoint creation permissions and permission to create the service-linked role if absent. IAM policies are managed separately; no node IAM permission is added.

No additional hourly endpoint charge. Cross-AZ data transfer can incur charges. See [AWS EICE documentation](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/connect-with-ec2-instance-connect-endpoint.html) and [IAM permissions](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/permissions-for-ec2-instance-connect-endpoint.html).

## Staged provisioning

Overlays that need a stable endpoint before launching nodes can set `provision_nodes = false` with the API NLB enabled, then supply generic `control_plane_user_data` and `worker_user_data` when enabling nodes. The default is unchanged for other overlays.

User data is sensitive when it contains credentials. Restrict access to EC2 user data, Terraform state and saved plans. Changing non-empty user data can replace an EC2 instance; this is not a configuration-update method for a running cluster.
