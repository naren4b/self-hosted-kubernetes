# Shared AWS Terraform module

OS-neutral module, not a deployment root. Use [Talos](../talos/terraform/) or [Ubuntu](../ubuntu/), each with its own provider, tfvars and state.

| File | Responsibility |
| --- | --- |
| network.tf | VPC, AZs, subnets, routing, NAT |
| security.tf | Security groups and management ports |
| compute.tf | EC2, encrypted EBS, IMDSv2 and optional user data |
| load-balancer.tf | Optional internal API NLB |
| instance-connect.tf | Optional IAM-authorized worker SSH/RDP endpoint |
| variables.tf / outputs.tf | Inputs, constraints, node inventory and network IDs |

Use non-overlapping CIDRs and separate state per cluster. One control plane or one NAT is not HA. Node-to-node traffic and node egress are unrestricted by port. The Talos overlay requires an internal NLB; its staged plan sets `provision_nodes = false` before generating configs and launching nodes.

Do not run plan, apply or destroy in this module. Existing deployments use their original state or a separately reviewed migration. Do not copy state between overlays.

## Optional worker access

EC2 Instance Connect Endpoint (EICE) supports SSH/RDP ports 22/3389 in this module, not Talos port 50000. It sits in the first private subnet, reaches only the worker security group and is not a replacement for NAT. Scope operator `ec2-instance-connect:OpenTunnel` permission to the endpoint and applicable remote port/private IP conditions; the provisioning identity needs endpoint creation and any necessary service-linked role permission. No node IAM permission is added. See [AWS EICE](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/connect-with-ec2-instance-connect-endpoint.html) and [IAM permissions](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/permissions-for-ec2-instance-connect-endpoint.html). Cross-AZ transfer can incur charges.

Protect state, plans and user data. Changing non-empty user data can replace an EC2 instance.
