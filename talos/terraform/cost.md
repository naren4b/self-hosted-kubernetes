# Talos on AWS: Phase 1 cost

Baseline estimate for the Phase 1 topology before NLB charges in Mumbai (ap-south-1), as of 2026-12-31. On-demand Linux, 730 hours per month, USD, before tax or credits. Actual bills depend on usage.

| Resource | Quantity | Unit price | Monthly |
| --- | ---: | ---: | ---: |
| EC2 t3.large | 2 | $0.0896/hour | $130.82 |
| Encrypted gp3 EBS | 100 GiB (2 x 50) | $0.0912/GiB-month | $9.12 |
| NAT Gateway | 1 | $0.056/hour | $40.88 |
| Public IPv4 | 2 (control plane and NAT EIP) | $0.005/hour | $7.30 |
| **Baseline subtotal** | | | **$188.12** |
| Internal Network Load Balancer | 1 | $0.0239/hour | $17.45 |
| **Fixed subtotal with NLB** | | | **$205.57** |
| Example NLB usage | Average 1 NLCU | $0.006/NLCU-hour | $4.38 |
| **Illustrative total at 1 NLCU** | | | **$209.95** |

At 730 hours, the NLB adds about $17.45 plus capacity usage. Averaging 1 NLCU adds $4.38. The baseline without an NLB is $188.12, comparable to an Ubuntu/kubeadm deployment with identical AWS resources. This is an estimate rather than a measured bill. The fixed-private-IP Talos alternative is not implemented.

## Variable charges

- NAT data processing: $0.056/GB, including inbound and outbound bytes processed. For example, 100 GB adds $5.60.
- Internet data transfer out, where applicable.
- Network Load Balancer capacity units (NLCU), based on traffic and connection usage.
- T3 surplus CPU credits, if applicable.
- Optional EBS snapshots or performance above the gp3 baseline.

## No separate hourly resource charge

VPC, subnets, route tables, Internet Gateway, security groups, Talos Linux and self-managed Kubernetes. Same-AZ private node traffic is generally free of EC2 data transfer charges. No EKS fee. The stable internal API NLB adds hourly and usage charges.

Stopping EC2 does not stop EBS, NAT Gateway or allocated Elastic IP charges. The auto-assigned public IP of the stopped control plane is normally released. Remove unused resources when the lab is finished; review any Terraform destroy plan first.

## Pricing references

- [AWS Elastic Load Balancing pricing](https://aws.amazon.com/elasticloadbalancing/pricing/)
- [Mumbai NLB rate estimate](https://cloud-credits.org/prices/nlb/ap-south-1)
- [AWS VPC pricing](https://aws.amazon.com/vpc/pricing/)
- [AWS EBS pricing](https://aws.amazon.com/ebs/pricing/)
- [AWS EC2 pricing](https://aws.amazon.com/ec2/pricing/on-demand/)
- [Mumbai EC2 t3.large rate](https://cloudcostdb.com/aws/instances/t3.large/)
- [Mumbai EBS storage rates](https://aws-pricing.com/ap-south-1.html)
- [Regional NAT gateway rates](https://sclpr.com/tools/nat-gateway-cost)

Regional unit rates are estimates from published pricing references, not a measured AWS bill.
