# Common platform components

## Prerequisites

- A healthy Kubernetes cluster and working kubectl access.

## Steps

1. Install the selected networking components (Cilium and Hubble).
2. Configure Gateway API and certificates.
3. Configure storage and optional [AWS workload identity (OIDC / IRSA)](aws-workload-identity/).
4. Install GitOps, identity, security and observability components.
5. Configure backup and recovery.

Apply OS-specific compatibility settings through the relevant track. Add component directories as they are implemented.
