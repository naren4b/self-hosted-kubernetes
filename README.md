# Self-hosted Kubernetes

Repeatable Kubernetes clusters on AWS EC2. Shared Terraform infrastructure, with independent OS tracks.

```mermaid
flowchart LR
    A[Shared Terraform] --> B[Talos]
    A --> C[Ubuntu]
    B --> D[Kubernetes + CNI]
    C --> D
    D --> E[Optional add-ons]
```

## Get started

```bash
git clone https://github.com/naren4b/self-hosted-kubernetes.git
cd self-hosted-kubernetes
```

| Track | Status |
| --- | --- |
| [Talos](talos/) | Working: Talos v1.15.0, Kubernetes v1.36.8 and Cilium v1.20.6 (3 control planes, 5 workers); in-place patch upgrades tested in disposable labs |
| [Ubuntu + kubeadm](ubuntu/) | Terraform overlay available; Kubernetes installation pending |

Follow the selected track's prerequisites and setup. Keep separate Terraform state per cluster.

## References

- [Shared Terraform module](terraform/)
- [Talos cluster lifecycle management](talos/cluster-lifecycle.md)
- [Common platform and optional add-ons](platform/)
- [Networking design reference](docs/kubernetes-networking/)
