The [terraform/](https://github.com/naren4b/self-hosted-kubernetes/tree/main/terraform?utm_source=chatgpt.com) directory is the common infrastructure layer for both Ubuntu and Talos.

## **1. Architecture**

terraform.tfvarsTerraformNetworkSecurity GroupsEC2 and EBSOptional NLBoutputs.tfTalos or Ubuntu Setup

## **2. Important files**

| File               | Responsibility                                 |
| ------------------ | ---------------------------------------------- |
| `provider.tf`      | AWS provider, version, region and default tags |
| `variables.tf`     | Input definitions, defaults and validation     |
| `terraform.tfvars` | Your deployment-specific values                |
| `network.tf`       | VPC, subnets, routes, Internet Gateway and NAT |
| `security.tf`      | Security groups and access restrictions        |
| `compute.tf`       | EC2 instances, AMI, disk and IMDSv2            |
| `load-balancer.tf` | Optional Kubernetes API load balancer          |
| `outputs.tf`       | IP addresses, node inventory and API endpoint  |

## **3. Network configuration**

**VPC:&#x20;**`10.80.0.0/16`

Single availability zone

**Public subnet:&#x20;**`10.80.0.0/20`

**Talos EC2**

Public IP + Private IP

Default route through Internet Gateway

**Private subnet:&#x20;**`10.80.128.0/20`

Empty in Phase 1. Available for future expansion.

The current code creates both public and private subnets, even though Phase 1 only uses the public subnet.

## **4. Security configuration**

| Port  | Purpose                     | Source                  |
| ----- | --------------------------- | ----------------------- |
| 50000 | Talos API                   | Admin IP                |
| 6443  | Kubernetes API              | Admin IP                |
| 22    | SSH                         | Not opened for Talos    |
| All   | Internal node communication | Cluster security groups |

EC2 also has encrypted gp3 storage and IMDSv2 protection.

## **5. Important configuration switches**

| Variable              | Phase 1 | Future HA profile |
| --------------------- | ------- | ----------------- |
| `az_count`            | 1       | 3                 |
| `control_plane_count` | 1       | 3                 |
| `worker_count`        | 0       | Configurable      |
| `enable_public_ip`    | `true`  | `false`           |
| `nat_gateway_mode`    | `none`  | `per_az`          |
| `enable_api_nlb`      | `false` | `true`            |

## **6. Terraform lifecycle**

initvalidateplanapplyoutputStatedestroy

| Command              | Purpose                          |
| -------------------- | -------------------------------- |
| `terraform init`     | Initialize backend and providers |
| `terraform validate` | Validate configuration           |
| `terraform plan`     | Preview infrastructure changes   |
| `terraform apply`    | Create or modify infrastructure  |
| `terraform output`   | Retrieve infrastructure details  |
| `terraform destroy`  | Remove managed infrastructure    |

**Boundary:** Terraform provisions the infrastructure and boots the Talos AMI. The `talos/` directory will handle machine configuration, Kubernetes bootstrap and cluster validation.

Phase 2 requires coordinated etcd membership and API endpoint changes. Increasing the Terraform node count alone does not create an HA Kubernetes cluster.
