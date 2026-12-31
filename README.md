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

## Prerequisites

- Git, Terraform 1.5 or later and AWS CLI.
- AWS credentials with the required permissions.
- A reviewed machine image and a trusted network access path.

## Setup

1. Clone this repository.

   ```bash
   git clone https://github.com/naren4b/self-hosted-kubernetes.git
   cd self-hosted-kubernetes
   ```

2. [Provision AWS infrastructure](terraform/).
3. Choose one installation track: [Ubuntu + kubeadm](ubuntu/) or [Talos](talos/).
4. [Install common platform components](platform/).

Choose one OS track per cluster. The node count, instance type and disk size are controlled by deployment variables. Use separate Terraform state for each cluster and environment.

## Status

Talos Phase 1 AWS infrastructure and the control plane have been deployed and checked. The private worker join, Ubuntu and platform workflows are pending. See [Talos](talos/) for the setup.

## References

- [Kubernetes networking](docs/kubernetes-networking/)

- [Kubeadm HA](https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/high-availability/)
- [Talos AWS installation](https://docs.siderolabs.com/talos/v1.15/platform-specific-installations/cloud-platforms/aws)
- [Talos Terraform example](https://github.com/siderolabs/contrib/tree/main/examples/terraform/aws)
