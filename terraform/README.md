# Common AWS infrastructure

One Terraform configuration for Ubuntu or Talos. Provision the VPC, subnets, security groups, EC2 nodes, encrypted disks and optional API load balancer.

| Example | Control plane | Workers | Zones |
| --- | ---: | ---: | ---: |
| development.tfvars.example | 1 | 1 | 1 |
| ha-testing.tfvars.example | 3 | 3 | 3 |
| production.tfvars.example | 3 | 3 | 3 |

Select the OS and reviewed AMI for each deployment. The examples are proposed inputs only; Terraform resources and variable declarations are pending. Use a separate state per cluster. Do not change the control-plane count of an existing cluster without an etcd membership plan.
