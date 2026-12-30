# Project instructions

Build a practical self-hosted Kubernetes platform with a shared Terraform infrastructure and independent Ubuntu and Talos tracks.

- Keep infrastructure provisioning independent of Kubernetes installation.
- Configure topology, instance types and disks through tfvars. Do not hardcode environment values.
- Use separate state for each cluster. A single control plane is for testing, not HA.
- Keep the base cluster minimal. Add common Kubernetes components in platform/.
- Preserve TLS, least privilege and secure defaults. Coordinate live control-plane scaling with etcd membership.
- Do not commit secrets, generated credentials, machine secrets, Terraform state or raw logs.
- Never provision, modify or destroy infrastructure without explicit owner approval.
- Use task branches and owner-reviewed PRs. Record actual test results; do not claim unverified production readiness.
- Keep documentation short. Add files and directories only when needed.
