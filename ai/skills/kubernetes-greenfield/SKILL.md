---
name: kubernetes-greenfield
description: Plan or guide a fresh self-hosted Kubernetes installation using the repository Terraform overlays and Talos Makefile. Use for greenfield setup, prerequisites, network provisioning, machine configurations, bootstrap, deployment profiles, cleanup planning and setup changes.
---

# Greenfield installation

Read [project instructions](../../../AGENTS.md) and the [agent](../../agents/self-hosted-kubernetes/Agent.md). Use the [Talos setup guide](../../../talos/README.md) and [Terraform overlay](../../../talos/terraform/README.md) as the source of truth. The [Ubuntu track](../../../ubuntu/README.md) must not be presented as implemented unless its own evidence confirms it.

## Workflow

1. Confirm the OS track, cluster/environment, Terraform state and authorized scope. Inspect the current tfvars and example without exposing personal CIDRs, credentials or state contents.
2. For a fresh Talos AWS deployment, check tools and AMI, review local tfvars and use an unused absolute configuration directory. Keep the same directory and Terraform state throughout the deployment.
3. Preserve the two-command setup from the repository root:

   ```bash
   make -C talos terraform
   make -C talos bootstrap
   ```

   The first target runs network/NLB provisioning, generates secrets and machine configs once, then provisions EC2 nodes with user data. The second checks authenticated Talos access, bootstraps etcd once, verifies Kubernetes API access and installs the saved CNI profile before checking all expected nodes. Default: Kubernetes v1.37.4, Flannel. Cilium v1.20.6 requires an explicit Kubernetes v1.36.x selection. Keep kube-proxy; do not migrate existing Flannel clusters.
4. Review both saved Terraform plans and require explicit approval before applying. Do not allow installation plans with deletion or replacement. Keep bootstrap confirmation and the existing marker guard.
5. Validate authenticated Talos access, Kubernetes readiness, node status, system pods and etcd health. Report observed results, not expected results.

## Guardrails

- Keep the installer greenfield. Do not add automatic migration, reset, deletion or existing-configuration reuse as a response to an intentional guard.
- An existing configuration directory is not proof of a live cluster, and empty Terraform state does not prove that AWS resources are absent. Use the troubleshooting skill to distinguish a fresh deployment, partial install and existing cluster.
- If the previous cluster was confirmed decommissioned, use a new configuration directory. Never overwrite or regenerate the secrets for a live cluster.
- Keep settings in tfvars and the common module OS-neutral. Avoid installing application-specific software in the base cluster.
- Do not claim speed, HA or production readiness without measured evidence. Record Bash/Make, mocked and live AWS validation separately.

For a requested cleanup, verify the target state, configuration and backups before presenting a destroy plan for separate approval. Do not destroy just to clear an error.
