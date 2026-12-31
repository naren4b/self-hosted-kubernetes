# Talos AWS Terraform overlay

The overlay owns Talos AMI, management port 50000, node sizes and generated configuration paths. The [shared module](../../terraform/) provisions generic AWS infrastructure.

```mermaid
flowchart TD
    A[Network and internal API NLB] --> B[Generate machine configurations]
    B --> C[EC2 launch with user data]
    C --> D[Public control plane]
    C --> E[Private worker]
    D --> F[Bootstrap etcd once]
    E --> G[Worker joins via stable API]
    F --> G
```

| Component | Phase 1 |
| --- | --- |
| AZs | 1 |
| Control plane | 1, public IP |
| Workers | 1, private IP |
| EBS | Encrypted gp3, sized in tfvars |
| API endpoint | Internal TCP NLB, port 6443 |
| Admin access | Trusted CIDR to public control plane, ports 50000 and 6443 |
| Worker egress | NAT Gateway |
| Worker configuration | EC2 user data; no EICE or relay |

Use [install.sh](../install.sh) as documented in the [setup guide](../README.md). The first stage creates infrastructure without instances, the next generates configurations for the stable API endpoint, and the final Terraform stage launches nodes.

See [cost.md](cost.md) for the additional NLB cost. No public worker IP or SSH key is required. The official guide uses an Auto Scaling Group; this initial lab retains fixed worker counts and uses an internal rather than internet-facing NLB.

This is a clean deployment workflow, not an in-place upgrade. Never reuse the old state with an active deployment. Changing machine user data can replace nodes. Protect the local machine configuration files and AWS user-data access.

## API endpoint decision

The kubelet on each worker needs a stable Kubernetes API endpoint, not the IP of a specific control-plane instance.

```mermaid
flowchart LR
    W[Private workers] -->|TCP 6443| E[Stable endpoint]
    E --> C[Control plane]
    E -.-> H[Future additional control planes]
```

| Pattern | Use case | Trade-off |
| --- | --- | --- |
| Predetermined private IP | Single control plane | No NLB hourly cost; IP must be available and maintained if replacing the node |
| Internal NLB | AWS HA control planes | Stable DNS and healthy target routing; ongoing hourly and capacity charges |
| VIP or local load balancer | Suitable on-premises HA networks | Depends on network design and operator-managed availability |
| Managed API endpoint | EKS | AWS manages the control-plane endpoint |

The validated Phase 1 uses the internal NLB. A fixed-private-IP variant without an NLB is a proposed cost optimization, not implemented or validated. Changing endpoints on a live cluster requires a separate migration plan.
