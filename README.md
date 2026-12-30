# Self-Hosted Kubernetes

Provision common AWS infrastructure and choose either Ubuntu with kubeadm or Talos Linux.

```mermaid
flowchart TD
  A[Terraform AWS Infrastructure] --> B[Ubuntu + kubeadm]
  A --> C[Talos Linux]
  B --> D[Working Kubernetes Cluster]
  C --> D
  D --> E[Common Platform Components]
```

## Setup

| Step | Directory |
| --- | --- |
| 1. Provision infrastructure | [terraform](terraform/) |
| 2A. Install Ubuntu Kubernetes | [ubuntu](ubuntu/) |
| 2B. Install Talos Kubernetes | [talos](talos/) |
| 3. Install common components | [platform](platform/) |

Choose one OS track per cluster. The node count, instance type and disk size are controlled by deployment variables. Use separate Terraform state for each cluster and environment.

## Status

Common AWS Terraform configuration is available for review. Ubuntu, Talos and platform installation workflows are pending. No infrastructure has been provisioned.

## References

- [Kubeadm HA](https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/high-availability/)
- [Talos AWS installation](https://docs.siderolabs.com/talos/v1.15/platform-specific-installations/cloud-platforms/aws)
- [Talos Terraform example](https://github.com/siderolabs/contrib/tree/main/examples/terraform/aws)
