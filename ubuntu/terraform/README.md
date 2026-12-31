# Ubuntu AWS Terraform overlay

Calls the [shared infrastructure module](../../terraform/). The Ubuntu AMI, EC2 SSH key pair, management port 22, node sizes and counts are configured here. The development example places the control plane in a public subnet and the worker in a private subnet with NAT egress.

## Plan

From the repository root:

```bash
cd ubuntu/terraform
cp terraform.tfvars.example terraform.tfvars
# Edit AMI, key pair, trusted admin CIDR and deployment values.
terraform init
terraform fmt
terraform validate
terraform plan -out=ubuntu.tfplan
```

Review the plan and AWS cost before applying. Use a trusted network path to access the private worker, for example SSH through an authorized jump host. This overlay has independent state; never copy Talos or old common-root state here.

Optional: enable `enable_instance_connect_endpoint = true` with `instance_connect_management_port = 22` for IAM-authorized SSH tunnelling to workers. See the [shared module](../../terraform/) for IAM and cost behavior.
