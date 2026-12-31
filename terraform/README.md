# Common AWS infrastructure

One Terraform root for any supported machine image. It creates a dedicated VPC, public and private subnets, security groups, EC2 nodes, encrypted gp3 disks and an optional internal API load balancer.

| Profile | Control plane | Workers | Zones | Nodes | NAT | API |
| --- | ---: | ---: | ---: | --- | --- | --- |
| Development | 1 | 1 | 1 | Public IP | None | Direct |
| HA testing | 3 | 3 | 3 | Private | Single | Internal NLB |
| Production | 3 | 3 | 3 | Private | Per zone | Internal NLB |

## Optional private workers

For a public control plane and private workers in a single AZ:

```hcl
enable_public_ip        = true
worker_enable_public_ip = false
worker_count            = 1
nat_gateway_mode        = "single"
```

Omitting `worker_enable_public_ip` preserves the existing placement for all nodes. NAT provides outbound internet access and incurs charges; it does not provide inbound management access. Arrange a trusted VPC-connected path to bootstrap private nodes. Review the plan: changing an existing worker's subnet or public IP setting can replace it.

## Plan

```bash
cd terraform
cp development.tfvars.example terraform.tfvars
# Edit terraform.tfvars: set the reviewed AMI, trusted admin CIDR, ports and optional key pair.
terraform init
terraform fmt -check
terraform validate
terraform plan
```

Review cost and the plan before running `terraform apply`. Then use `terraform output -json` for the node inventory and Kubernetes API endpoint.

- Use a separate state for each cluster and a protected, locked remote backend before production.
- Select a pinned AMI from a trusted owner. Confirm its OS, architecture and minimum disk size.
- The API endpoint is private. Use a trusted network path (VPN, jump host or runner in the VPC). Public development nodes may be reached from the configured admin CIDR and explicitly configured management ports.
- Private nodes need NAT or another outbound path for downloads. Single NAT is not HA. NAT, NLB, public IPv4 addresses and EC2 incur charges.
- Keep VPC, pod and service networks separate. Node-to-node traffic and node egress are currently unrestricted by port. No node IAM role is created automatically.
- Terraform does not install or configure Kubernetes. Changing AMI, zone count, node count or disk settings may replace nodes or lose data. Plan etcd membership, drain and backups before changes.

## Existing profiles

New deployments use generic `admin_ports` and `key_pair_name` inputs. Existing profiles may keep the deprecated `node_os` and `ssh_key_name` values for now, preserving their current tags, key pair and single management port. Do not replace an existing tfvars with an example. Review a plan against the existing state before any apply.

The single-AZ Talos infrastructure has been deployed and its control plane validated. Changes in this PR need Terraform validation and a plan against the existing state.
