# Common AWS infrastructure

Provision a dedicated VPC, subnets, security groups, EC2 instances, encrypted gp3 disks and an optional internal API load balancer. This configuration does not install or configure software on the instances.

| Profile | Control plane | Workers | Zones | Nodes | NAT | API |
| --- | ---: | ---: | ---: | --- | --- | --- |
| Development | 1 | 1 | 1 | Public IP | None | Direct |
| HA testing | 3 | 3 | 3 | Private | Single | Internal NLB |
| Production | 3 | 3 | 3 | Private | Per zone | Internal NLB |

## Prerequisites

- Terraform 1.5 or later and AWS CLI configured with appropriate AWS permissions.
- A reviewed AMI ID for your region, compatible with the instance type and disk size.
- A trusted management network or private access path for private nodes.
- An existing EC2 key pair if required by the selected image.
- Separate Terraform state per cluster. Configure a protected, locked remote backend before production.

## Step 1. Configure

```bash
cd terraform
cp development.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`. Set the region, AMI, topology, instance types, disks and networking. Set `admin_cidr` and `admin_ports` only when management access is required. No management ports are open by default. The Kubernetes API uses port 6443 and is managed separately.

## Step 2. Initialize and validate

```bash
aws sts get-caller-identity
terraform init
terraform fmt -check
terraform validate
```

## Step 3. Review the plan

```bash
terraform plan -out=cluster.tfplan
```

Confirm the AWS account, region, resource changes and costs. NAT, NLB, public IPv4 addresses and EC2 incur charges.

## Step 4. Provision

```bash
terraform apply cluster.tfplan
```

## Step 5. Get the outputs

```bash
terraform output
terraform output -json nodes
```

Use the node inventory and private API endpoint in the next installation step.

## Notes

- Keep VPC, pod and service networks separate. Node-to-node traffic and outbound traffic are currently unrestricted by port.
- Private nodes need NAT or another outbound path for downloads. Single NAT is not highly available.
- Changing the AMI, zones, node count or disk settings can replace nodes or lose data. Plan backups and cluster membership changes first.
- Do not commit local tfvars, state, plan files, credentials or live infrastructure outputs.

Terraform validation and live deployment are pending.
