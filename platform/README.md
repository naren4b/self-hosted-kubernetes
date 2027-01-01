# Common platform components

Shared across both OS tracks. The base cluster installs only Kubernetes and its CNI.

| Component | Status |
| --- | --- |
| [Cilium + Hubble](cilium/) | Installed during Talos bootstrap; validated on eight nodes |
| [AWS workload identity (OIDC / IRSA)](aws-workload-identity/) | Optional Terraform and configuration reference; live validation pending |
| [EBS gp3 StorageClass](aws-ebs-csi/) | Optional definition; CSI driver and IRSA integration pending |
| Argo CD, N42 Gateway API, cert-manager | Optional add-ons, separate from cluster creation; no installation automation here |

Apply OS-specific settings in each OS track. Optional add-ons can be managed independently through Argo CD. Use a separate application traffic entry point rather than the Kubernetes API NLB. Remove cloud-backed workloads and verify their resources are released before destroying a disposable cluster.
