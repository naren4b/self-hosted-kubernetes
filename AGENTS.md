# Project instructions

Build a practical self-hosted Kubernetes platform with a shared Terraform infrastructure and independent Ubuntu and Talos tracks.

- Keep infrastructure provisioning independent of Kubernetes installation and operating system choice. Keep terraform/ an OS-neutral module with generic inputs. Keep providers, OS-specific access defaults, tfvars and state in each track's Terraform overlay.
- Configure topology, instance types and disks through tfvars. Do not hardcode environment values.
- Use separate state for each cluster. A single control plane is for testing, not HA.
- Keep the base cluster minimal. Add common Kubernetes components in platform/.
- Preserve TLS, least privilege and secure defaults. Coordinate live control-plane scaling with etcd membership.
- This is a public repository. Use generic examples. Do not commit personal infrastructure details, credentials, account IDs, trusted IP addresses, generated configuration, Terraform state, plans or raw logs.
- Never provision, modify or destroy infrastructure without explicit owner approval.
- Use task branches and owner-reviewed PRs. Record actual test results; do not claim unverified production readiness.
- Keep documentation short, with prerequisites followed by numbered setup steps. Add files and directories only when needed.
