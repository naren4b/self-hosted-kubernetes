# Self-Hosted Kubernetes

Provision common AWS infrastructure and choose either Ubuntu with kubeadm or Talos Linux.

```mermaid
flowchart TD
  B[Ubuntu overlay] --> A[Shared AWS Terraform module]
  C[Talos overlay] --> A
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

2. Choose a track: [Ubuntu + kubeadm](ubuntu/) or [Talos](talos/).
3. Provision AWS infrastructure from the selected track's Terraform overlay. Both call the [shared module](terraform/).
4. Configure the OS and Kubernetes, then [install common platform components](platform/).

Choose one OS track per cluster. The node count, instance type and disk size are controlled by deployment variables. Use separate Terraform state for each cluster and environment.

## Status

The Talos AWS workflow now uses boot-time machine configurations and a stable internal API NLB. The previous manual-config lab is not compatible with this clean deployment workflow. The single-AZ Talos AWS lab was validated: Talos v1.15.0, Kubernetes v1.38.0, one Ready control plane and one Ready private worker. See [Talos validation and setup](talos/) and [endpoint trade-offs](talos/terraform/). This release profile defaults to Kubernetes v1.37.4 with Flannel. Cilium v1.20.6 is offered only with an explicit Kubernetes v1.36.x selection. The release profile needs fresh AWS validation. Ubuntu installation and the remaining common platform workflows are pending.

## References

- [Kubernetes networking](docs/kubernetes-networking/)

- [Kubeadm HA](https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/high-availability/)
- [Talos AWS installation](https://docs.siderolabs.com/talos/v1.15/platform-specific-installations/cloud-platforms/aws)
- [Talos Terraform example](https://github.com/siderolabs/contrib/tree/main/examples/terraform/aws)
