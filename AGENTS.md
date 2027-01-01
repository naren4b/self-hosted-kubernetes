# Project instructions

Build a practical self-hosted Kubernetes platform with a shared Terraform infrastructure and independent Ubuntu and Talos tracks.

- Keep infrastructure provisioning independent of Kubernetes installation and operating system choice. Keep terraform/ an OS-neutral module with generic inputs. Keep providers, OS-specific access defaults, tfvars and state in each track's Terraform overlay.
- Configure topology, instance types and disks through tfvars. Do not hardcode environment values.
- Use separate state for each cluster. A single control plane is for testing, not HA.
- Keep the base cluster minimal: infrastructure, Kubernetes and CNI. Keep common components in platform/. Argo CD, storage and ingress are optional and must not run as part of cluster creation.
- Preserve TLS, least privilege and secure defaults. Coordinate live control-plane scaling with etcd membership.
- This is a public repository. Use generic examples. Do not commit personal infrastructure details, credentials, account IDs, trusted IP addresses, generated configuration, Terraform state, plans or raw logs.
- Never provision, modify or destroy infrastructure without explicit owner approval.
- Use task branches and owner-reviewed PRs. Record actual test results; do not claim unverified production readiness.
- Keep documentation short, with prerequisites followed by numbered setup steps. Add files and directories only when needed.

## Agent and follow-up skills

For installation, troubleshooting or cluster lifecycle follow-ups, read the [self-hosted Kubernetes agent](ai/agents/self-hosted-kubernetes/Agent.md) and the relevant skill linked there.

- Talos installation stays greenfield with two Make targets. Do not add automatic recovery or migration behavior to bypass an intentional one-time safety check.
- Diagnose pasted errors before changing the repository. Ask only for missing evidence, give a concise next safe action and expand only on request.
- Keep agent definitions and skills in the owner repository's `ai/` tree. Use the latest runbooks as the technical source of truth.
