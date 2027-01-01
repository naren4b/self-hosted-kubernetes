# Ubuntu on AWS

Terraform infrastructure is available. Kubernetes installation and validation are pending.

## Prerequisites

AWS CLI, Terraform, a supported Ubuntu AMI, existing EC2 key pair, a trusted admin IPv4 CIDR and an authorized path to the private worker/API. Configure `key_pair_name` and `admin_cidr`; SSH port 22 is the default.

## Provision infrastructure

```bash
cd ubuntu/terraform
cp -n terraform.tfvars.example terraform.tfvars
# Edit AMI, key pair, trusted admin CIDR and deployment values.
terraform init
terraform fmt
terraform validate
terraform plan -out=ubuntu.tfplan
```

Review the plan and cost before applying. This overlay uses independent state and calls the [shared AWS module](../terraform/). The example has a public control plane and private worker. Optional IAM-authorized worker SSH tunnelling: set `enable_instance_connect_endpoint = true` and `instance_connect_management_port = 22`.

## Kubernetes (pending)

Prepare Ubuntu, install containerd and kubeadm, initialize the control plane, join workers, install the CNI and validate. Reuse suitable code from [naren4b/kubernetes](https://github.com/naren4b/kubernetes) without modifying that repository.
