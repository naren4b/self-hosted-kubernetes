# Common platform components

## Prerequisites

- A healthy Kubernetes cluster and working kubectl access.

## Steps

1. Install [Cilium and Hubble](cilium/) as part of cluster bootstrap (optional in this Talos release; requires Kubernetes 1.36.x).
2. Configure N42 Gateway, Gateway API and cert-manager. Use a separate application traffic entry point; never reuse the Kubernetes API NLB. Pending implementation and validation.
3. Configure AWS workload identity (OIDC / IRSA) using the [common Terraform setup](aws-workload-identity/), then [EBS CSI and an encrypted gp3 StorageClass](aws-ebs-csi/). EBS volumes are AZ-bound and intended for single-node read/write filesystem workloads. Pending integration and validation.
4. Install GitOps, identity, security and observability components.
5. Configure backup and recovery.

Apply OS-specific compatibility settings through the relevant track. Add component directories as they are implemented.
