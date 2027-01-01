# Talos AWS Terraform overlay

Configure region, AMI, topology, disk sizes, egress and trusted admin access in [terraform.tfvars.example](terraform.tfvars.example). See the [setup guide](../README.md) for the complete workflow and [variables](variables.tf) for defaults and constraints.

The [shared module](../../terraform/) creates the network, encrypted gp3 root disks and EC2 nodes. This overlay reads the generated control-plane and worker machine configs and supplies them as user data.

| Access | Design |
| --- | --- |
| Kubernetes API | Stable internal NLB on TCP 6443; multiple control planes in three AZs |
| Talos administration | Trusted admin CIDR to the public control plane on TCP 50000 |
| Private workers | EC2 user data and NAT egress; no SSH, EICE or relay |

The NLB adds hourly and capacity charges. See the [dated cost estimate](cost.md). Fixed-private-IP, no-NLB and on-premises VIP alternatives are not implemented here.

Use the Make workflow; it provisions the network before generating machine configs and launching nodes. Do not change user data to update running nodes: it can trigger replacement. Protect state, user data and saved plans. Fixed worker counts are used; no Auto Scaling Group.
