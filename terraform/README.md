# Common AWS infrastructure

One Terraform root for Ubuntu or Talos. It creates a dedicated VPC, public and private subnets, security groups, EC2 nodes, encrypted gp3 disks and an optional internal API load balancer.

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

Omitting `worker_enable_public_ip` preserves the existing placement for all nodes. NAT provides outbound internet access and incurs charges; it does not provide inbound management access. Arrange a trusted VPC-connected path to bootstrap private nodes (TCP 50000 for Talos). Review the plan: changing an existing worker's subnet or public IP setting can replace it.

## Optional worker management endpoint

Use an EC2 Instance Connect Endpoint (EICE) for IAM-authorized TCP access to workers without public IPs or a bastion.

```hcl
enable_instance_connect_endpoint = true
instance_connect_management_port = 22
```

Set the management port to the required service port. The endpoint is in the first private subnet and can reach only the worker security group on that port. No inbound rule is needed on the endpoint. It does not replace NAT for outbound access.

Grant the operator `ec2-instance-connect:OpenTunnel` on the endpoint ARN, restricted by `ec2-instance-connect:remotePort` and `ec2-instance-connect:privateIpAddress` as appropriate. The operator may also need `ec2:DescribeInstances` and `ec2:DescribeInstanceConnectEndpoints`. IAM permissions are managed separately, not attached to node roles. The provisioning identity needs endpoint creation permissions and permission to create its service-linked role if missing.

The endpoint has no separate hourly charge; cross-AZ data transfer may incur charges. Check endpoint quotas before enabling it. See [AWS EICE documentation](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/connect-with-ec2-instance-connect-endpoint.html) and [IAM permissions](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/permissions-for-ec2-instance-connect-endpoint.html).

## Plan

```bash
cd terraform
cp development.tfvars.example terraform.tfvars
# Edit terraform.tfvars: select OS, reviewed regional AMI, admin CIDR and SSH key (Ubuntu).
terraform init
terraform fmt -check
terraform validate
terraform plan
```

Review cost and the plan before running `terraform apply`. Then use `terraform output -json` for the node inventory and Kubernetes API endpoint.

- Use a separate state for each cluster and a protected, locked remote backend before production.
- Select a pinned AMI from a trusted owner. Confirm its OS, architecture and minimum disk size.
- The API endpoint is private. Use a trusted network path (VPN, jump host or runner in the VPC). Public development nodes may be reached from the configured admin CIDR; Ubuntu needs an existing SSH key. Talos uses TCP 50000.
- Private nodes need NAT or another outbound path for downloads. Single NAT is not HA. NAT, NLB, public IPv4 addresses and EC2 incur charges.
- Keep VPC, pod and service networks separate. Node-to-node traffic and node egress are currently unrestricted by port. No node IAM role is created automatically.
- Terraform does not install Kubernetes or configure Talos. Changing AMI, zone count, node count or disk settings may replace nodes or lose data. Plan etcd membership, drain and backups before changes.

Validation and live deployment are pending.
