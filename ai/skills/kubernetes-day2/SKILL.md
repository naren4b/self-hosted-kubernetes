---
name: kubernetes-day2
description: Plan and guide cluster lifecycle operations on an existing self-hosted Kubernetes cluster, including Talos OS and Kubernetes upgrades, certificate and CA rotation, IRSA key rotation, scaling, monitoring, security, backup and recovery. Use for maintenance, change reviews and operational incidents after installation.
---

# Cluster Lifecycle Management

Read [project instructions](../../../AGENTS.md), the [agent](../../agents/self-hosted-kubernetes/Agent.md) and the [cluster lifecycle runbook](../../../talos/cluster-lifecycle.md). Consult the [machine config cheat sheet](../../../talos/machine-config-cheat-sheet.md) and [common AWS workload identity](../../../platform/aws-workload-identity/README.md) when applicable. Verify version-specific operations against official Talos or Kubernetes documentation before recommending execution.

## Workflow

1. Identify the operation, the target cluster, installed versions, topology and current health. Do not apply the fresh installer to a running cluster.
2. Determine the affected layer: AWS/Terraform, Talos OS, Kubernetes control plane, or common platform component.
3. State impact, prerequisites, backup, rollback or recovery path, and validation. For HA, preserve etcd quorum and workload availability. A single control plane or worker can be interrupted during maintenance.
4. Use a dry run or reviewed plan where supported. Obtain explicit owner approval for live changes. Do not change multiple trust domains or cluster layers at once without a separate plan.
5. Execute only the approved operation if access is available. Verify health, API access, workloads and operation-specific postconditions before proceeding. Record actual evidence and outstanding risks.

## Operation selection

- OS upgrade and rollback: talosctl, approved compatible image, one node at a time; OS rollback is not Kubernetes rollback.
- Kubernetes upgrade: talosctl upgrade-k8s for Talos; follow the supported version path. Ubuntu/kubeadm is a separate workflow.
- Certificates: Talos handles server certificate renewal; restart kubelet at least annually. Renew client credentials separately and use the root CA rotation dry run when needed. Protect the updated secrets bundle and future node configs. Do not blindly apply Terraform user-data changes to live nodes.
- IRSA: treat JWT signing keys separately from TLS CAs. Retain both verification keys during a planned staged rotation; verify STS access and IAM trust before removing old keys.
- Scaling: coordinate Terraform, node drain, etcd membership and load-balancer targets. Never bootstrap etcd again simply to add nodes.
- Backup and restore: verify etcd snapshots, current machine configs, secrets and workload volumes separately. Test recovery and do not reset or restore an active cluster without an approved recovery plan.
- Monitoring, network, storage and security: inspect health and capacity; keep application or add-on changes in platform components rather than the base installer.

Prefer the Make targets in the runbook (`scale-workers`, `upgrade-os`, `upgrade-k8s`, `cert-status`, `renew-kubeconfig`) over ad hoc scripts. Never bypass plan, health, TLS or launch-profile checks. Use the runbook's commands rather than copying long procedures into responses. For interactive follow-ups, answer one operation at a time and offer details only on request. Report documented, dry-run, locally tested and live-validated status separately.
