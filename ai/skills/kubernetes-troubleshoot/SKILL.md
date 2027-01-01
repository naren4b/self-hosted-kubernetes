---
name: kubernetes-troubleshoot
description: Diagnose follow-up errors from Terraform, Talos Make targets, bootstrap, kubeconfig, etcd, node readiness and AWS connectivity. Use when the owner pastes logs, a failing command, or asks for root cause and the next safe action.
---

# Cluster troubleshooting

Read [project instructions](../../../AGENTS.md), the [agent](../../agents/self-hosted-kubernetes/Agent.md), applicable [install script](../../../talos/install.sh), [Makefile](../../../talos/Makefile) and [setup guide](../../../talos/README.md).

## Diagnose first

1. Identify the failed command, error and last successful stage. Inspect the relevant repository code before suggesting a fix.
2. Classify it as an expected safety guard, missing prerequisite, configuration mismatch, infrastructure error, Talos API error or Kubernetes error.
3. Gather only the necessary read-only evidence. Use the correct state, region, credentials, talosconfig and kubeconfig for the target cluster. Do not assume cloud or local terminal access.
4. Give the likely cause and one safe next command. State what the result will establish. If evidence is missing, ask the owner for the relevant redacted output.
5. Change code only when specifically requested or when the owner authorizes a defect fix. Do not confuse an expected guard with a bug.

## Common situations

| Symptom | First check |
| --- | --- |
| Configuration directory already exists | Is the intended Terraform state for a previous, partial or active deployment? |
| Existing nodes or deletion/replacement blocked | Review state and plan, stop installation rather than bypass the guard |
| Missing controlplane.yaml / verify failed after retries | Check whether provisioning completed and both Make targets used the same configuration directory |
| Missing or mismatched API endpoint in config | Compare current Terraform NLB output and saved config endpoint without printing secrets |
| Talos API unavailable | Check EC2 status, reachable endpoint, trusted CIDR and TCP 50000, then authenticated Talos version |
| Bootstrap failed or uncertain | Check actual etcd service and member state; do not bootstrap again blindly |
| Kubeconfig or API access fails | Check authenticated Talos access, API readiness and NLB TLS hostname verification |
| API ready but no nodes registered | Wait for expected node private IPs from Terraform to appear as Ready; use the same bootstrap marker and config to resume readiness checks |
| Worker NotReady / system pods failing | Check node conditions, events, kubelet logs, CNI, DNS and network routes |
| Certificate or token problem | Distinguish client certificate, server certificate, root CA and service account signing key; use the cluster lifecycle skill |

### Existing configuration directory example

From the repository root:

```bash
terraform -chdir=talos/terraform state list
```

A local configuration directory is intentionally protected by the greenfield installer. If the previous cluster is confirmed destroyed and a fresh deployment is intended:

```bash
export TALOS_CONFIG_DIR="$PWD/talos/.local/aws-userdata-$(date +%s)"
make -C talos terraform
make -C talos bootstrap
```

Keep the same directory in both commands. Only run them after owner approval. For an existing cluster, use current credentials and the cluster lifecycle runbook. For a partial deployment, resume the specific documented stage after reviewing state and plans; never generate new trust material. Do not delete the directory or overwrite it to bypass the guard.

### Missing machine configuration example

If bootstrap reports missing controlplane.yaml or worker.yaml, check the configuration directory and Terraform state before retrying:

```bash
printf '%s\n' "${TALOS_CONFIG_DIR:-$PWD/talos/.local/aws-userdata}"
ls -la "${TALOS_CONFIG_DIR:-$PWD/talos/.local/aws-userdata}"
terraform -chdir=talos/terraform state list
```

Ask for the last relevant lines of the Terraform step, with sensitive details removed. Missing local files cannot be fixed by waiting for API readiness. If Step 1 failed, identify which stage failed; if it succeeded using another directory, select that exact directory. Do not generate replacement cluster credentials or run bootstrap before the correct config and infrastructure are verified.

## Response

Lead with the cause, then the smallest safe next action. Distinguish confirmed evidence from inference. Do not provide unrelated troubleshooting text. Redact secrets, tokens, IPs and identifiers in public documentation. Ask whether the owner wants a deeper RCA or a change only when useful.
