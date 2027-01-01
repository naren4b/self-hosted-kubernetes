# Self-hosted Kubernetes: OS upgrade test

Disposable test branch for Talos v1.14.8 and Kubernetes v1.36.8. Test the in-place Talos v1.14.8 to v1.14.9 patch upgrade. Talos 1.14 is past community support; use `main` for the latest release.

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
git clone --branch release/talos-v1.14.8-k8s-v1.36.8 https://github.com/naren4b/self-hosted-kubernetes.git
cd self-hosted-kubernetes
```

| Track | Status |
| --- | --- |
| [Talos](talos/) | Pinned upgrade test: Talos v1.14.8, Kubernetes v1.36.8, Cilium v1.20.6. Live verification pending. |
| [Ubuntu + kubeadm](ubuntu/) | Terraform overlay available; Kubernetes installation pending |

Follow the selected track's prerequisites and setup. Keep separate Terraform state per cluster.

## References

- [Shared Terraform module](terraform/)
- [Talos cluster lifecycle management](talos/cluster-lifecycle.md)
- [Common platform and optional add-ons](platform/)
- [Networking design reference](docs/kubernetes-networking/)
