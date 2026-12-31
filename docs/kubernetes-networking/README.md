# Kubernetes Networking: AWS VPC CNI vs Cilium Overlay

**Discussion checkpoint:** 31 December 2026  
**Project:** [naren4b/self-hosted-kubernetes](https://github.com/naren4b/self-hosted-kubernetes)

A practical reference for designing production-oriented self-hosted Kubernetes on Ubuntu or Talos, with Amazon EKS as the managed Kubernetes reference. Includes IP planning, networking, AWS IAM, security, performance and large-scale deployment.

> **Decision so far:** Prefer a shared Cilium overlay configuration for the portable self-hosted tracks. Keep AWS VPC CNI as a strong reference for AWS-native EKS. This is a design proposal, not a production benchmark or an approved deployment.

## 1. Three address spaces

![IP address planning mind map](assets/ip-mindmap.png)

| Address space | Owner | Example | What uses it |
|---|---|---|---|
| Infrastructure | AWS or on-prem network team | 10.80.0.0/16 | Hosts, EC2 interfaces, NLB, NAT |
| Pod | CNI/IPAM | 10.244.0.0/16 | Pods with Cilium overlay |
| Service | Kubernetes API server | 10.96.0.0/12 | Virtual ClusterIP services |

Think of the node IP as the building address, the Pod IP as an apartment address and the Service IP as the reception desk directing visitors to available apartments.

A ClusterIP is not allocated from an EC2 ENI. AWS VPC CNI and Cilium both use Kubernetes Service CIDRs for ClusterIP assignment. A LoadBalancer service may additionally require AWS infrastructure IPs.

## 2. AWS vs on-premises addressing

| | AWS | On-premises |
|---|---|---|
| Network boundary | VPC | Data center network / VRF |
| Subdivision | Subnet | VLAN / subnet |
| Host address | AWS ENI allocation | DHCP or static configuration |
| Physical network | Managed by AWS | Managed by network team |
| Kubernetes node IP | Host address | Host address |
| Overlay Pod address | Cilium | Cilium |

Both environments can use the same private IPv4 addressing principles. AWS automates more of the underlying infrastructure.

Standard private address spaces:

- 10.0.0.0/8
- 172.16.0.0/12
- 192.168.0.0/16

Other useful ranges:

| Range | Meaning |
|---|---|
| 0.0.0.0/0 | All IPv4 destinations, e.g. default route |
| x.x.x.x/32 | One IPv4 address, e.g. trusted administrator |
| 127.0.0.0/8 | Loopback |
| 169.254.169.254/32 | EC2 instance metadata endpoint |

### Overlapping ranges

Two connected networks must have an unambiguous route to their destinations. Two isolated sites can reuse an address space, but connecting them through VPN, peering or direct routing may create conflicts. NAT or separate routing domains can sometimes resolve overlap, at the cost of complexity.

```mermaid
flowchart LR
  R[Router] --> A[AWS VPC 10.80.0.0/16]
  R --> B[On-prem LAN 10.80.0.0/16]
  A --> C[10.80.0.10]
  B --> D[10.80.0.10]
```

The two destinations cannot be distinguished in an ordinary shared routing domain.

Overlap also occurs when one CIDR is contained within another. For example, the default Cilium cluster-pool CIDR 10.0.0.0/8 includes the VPC 10.80.0.0/16. Do not use that default with this VPC.

## 3. Common AWS infrastructure

Current reviewed Terraform design uses a dedicated VPC, splits its CIDR with four additional prefix bits and creates public and private subnets per selected availability zone.

| 3-AZ example | CIDR | Range |
|---|---|---|
| VPC | 10.80.0.0/16 | 10.80.0.0 to 10.80.255.255 |
| Public AZ 1 | 10.80.0.0/20 | 10.80.0.0 to 10.80.15.255 |
| Public AZ 2 | 10.80.16.0/20 | 10.80.16.0 to 10.80.31.255 |
| Public AZ 3 | 10.80.32.0/20 | 10.80.32.0 to 10.80.47.255 |
| Private AZ 1 | 10.80.128.0/20 | 10.80.128.0 to 10.80.143.255 |
| Private AZ 2 | 10.80.144.0/20 | 10.80.144.0 to 10.80.159.255 |
| Private AZ 3 | 10.80.160.0/20 | 10.80.160.0 to 10.80.175.255 |

Each /20 subnet has 4,096 addresses and 4,091 AWS-assignable addresses. AWS reserves the first four and last address.

| CIDR | Total IPv4 addresses | AWS-assignable subnet addresses |
|---|---:|---:|
| /16 | 65,536 | 65,531 |
| /20 | 4,096 | 4,091 |
| /22 | 1,024 | 1,019 |
| /24 | 256 | 251 |
| /28 | 16 | 11 |

This table refers to AWS **subnets**, not delegated prefix capacity or Cilium Pod allocation.

The following network plan is proposed for the two self-hosted tracks, subject to review against connected networks:

```yaml
infrastructureCIDR: "10.80.0.0/16"
podCIDR: "10.244.0.0/16"
serviceCIDR: "10.96.0.0/12"
```

Use a unique, centrally planned address allocation for each connected environment. The example above is not a universal multi-region plan.

## 4. AWS VPC CNI vs Cilium overlay

![CNI address comparison](assets/cni-comparison.png)

| Capability | AWS VPC CNI | Cilium cluster-pool overlay |
|---|---|---|
| Node address | VPC subnet | VPC or LAN subnet |
| Pod address | VPC subnet via ENI or prefix | Separate Pod CIDR |
| Service ClusterIP | Kubernetes Service CIDR | Kubernetes Service CIDR |
| Routing across nodes | Native VPC routing | VXLAN or Geneve tunnel |
| AWS networking API dependency | Yes | No for overlay Pod address allocation |
| Native direct Pod reachability in VPC | Yes, subject to routing and security | Not normally |
| AWS network security integration | Native | Node-level controls plus Cilium policies |
| On-prem portability | AWS-specific | High |

Cilium also supports AWS ENI IPAM and native routing, including non-overlay modes. The distinction is IPAM and routing mode, not just the CNI brand.

### ENI limits and Pod density

An m5.large supports 3 ENIs and 10 IPv4 addresses per ENI.

```text
3 ENIs x (10 IP slots - 1 primary IP) = 27 secondary IP slots
Conventional maxPods = 27 + 2 host-network system Pods = 29
```

The actual scheduling ceiling depends on EKS, kubelet, the node configuration and resources. Network features can reduce available slots.

With prefix delegation, each eligible secondary slot can hold a /28 prefix of 16 addresses. This increases potential address capacity without adding more ENIs. It requires contiguous subnet blocks; the actual Pod limit is still constrained by kubelet and EKS settings. EKS Auto Mode manages prefixes automatically but uses conservative IPv4 Pod density limits that account for fragmentation.

With Cilium overlay, a node can receive a /24 Pod block from an independent cluster pool. That block contains 256 addresses before reservations. Cilium reserves addresses for its own needs; do not assume 254 schedulable application Pods.

The EC2 network throughput and packet-rate limits still apply.

## 5. Performance and security

```mermaid
flowchart LR
  subgraph Native["Native routing"]
    P1[Pod A] --> V[VPC routing] --> P2[Pod B]
  end
  subgraph Overlay["Overlay routing"]
    P3[Pod A] --> N1[Node A] --> T[VXLAN / Geneve] --> N2[Node B] --> P4[Pod B]
  end
```

VXLAN adds approximately 50 bytes of encapsulation overhead for a typical IPv4 underlay.

| Underlay MTU | Approximate VXLAN overhead | Inner MTU |
|---|---:|---:|
| 1500 bytes | 3.33% | 1450 |
| 9000 bytes | 0.56% | 8950 |

These are header overhead calculations, not measured throughput losses. Jumbo frames require support along the complete path. Encryption and other encapsulation can change the effective MTU.

| Factor | AWS VPC CNI | Cilium overlay |
|---|---|---|
| Cross-node packet handling | Native routing | Encapsulation / decapsulation |
| MTU | Underlay configuration | Lower effective MTU |
| CPU and latency | No overlay processing | Additional work possible |
| Same-node communication | Local | Local, no cross-node tunnel |
| Security groups for Pods | Supported with compatible configuration | Not directly available in pure overlay |
| Kubernetes NetworkPolicy | Supported | Supported |
| Identity / DNS / L7 policy | Depends on integrated capabilities | Cilium supports granular policies |
| Flow visibility | VPC Flow Logs | Hubble plus infrastructure telemetry |
| Encryption | Depends on infrastructure and application | Optional WireGuard or IPsec |

An overlay tunnel is not inherently encrypted. Explicitly configure encryption when required; application TLS remains valuable.

Test throughput, tail latency, CPU, packets per second, retransmissions, MTU and policy enforcement. Jenkins, GitLab and Harbor may have different requirements from Kafka, distributed storage or GPU workloads.

## 6. IAM and security boundaries

![IAM and network source flow](assets/iam-source-ip.png)

There are two distinct IAM requirements:

1. **CNI IAM role:** AWS VPC CNI and Cilium ENI IPAM need AWS networking API permissions to allocate ENIs and IPs. Cilium cluster-pool overlay does not need those API permissions for Pod IP allocation.
2. **Application IAM role:** The Pod must authenticate and be authorized to use AWS APIs independently of its Pod IP.

```mermaid
sequenceDiagram
  participant P as Application Pod
  participant S as Kubernetes Service Account
  participant T as AWS STS
  participant A as S3 / AWS API
  S-->>P: Projected signed token
  P->>T: AssumeRoleWithWebIdentity
  T-->>P: Temporary AWS credentials
  P->>A: Signed authorized request
  A-->>P: Response
```

This is an OIDC/IRSA flow. Self-managed Kubernetes requires a trusted OIDC issuer, public discovery/JWKS documents or another supported discovery path, protected signing keys, token projection, and an IAM trust policy scoped to the service account and audience. S3 can host public verification documents; it does not issue tokens.

| Platform | Workload identity |
|---|---|
| Standard EKS | IRSA or EKS Pod Identity with supported setup |
| Self-managed Talos / Ubuntu | Self-hosted OIDC with AWS STS |
| On-premises | OIDC federation or IAM Roles Anywhere, as appropriate |

Retain IMDSv2 with hop limit 1 unless a reviewed use case requires otherwise. This is defense in depth, not complete isolation of all privileged or host-network Pods. Enforce explicit metadata-access policy where needed.

### IP-based IAM conditions

| Condition | Meaning | Overlay consideration |
|---|---|---|
| aws:SourceIp | Public request IP | Uses public egress address, e.g. NAT Elastic IP |
| aws:VpcSourceIp | Private source IP through a VPC endpoint | May be translated node/egress IP when SNAT is used |
| aws:SourceVpc | VPC associated with the endpoint path | Restrict network boundary when supported |
| aws:SourceVpce | VPC endpoint identifier | Restrict requests to permitted endpoints |
| Role trust / permission policies | Identity and allowed actions | Independent of Pod IP |

AWS evaluates the source visible to the service. Do not assume it sees the original Pod IP in either networking model. Source NAT, public versus private endpoints, CNI settings and service-to-service calls matter. Check the specific service and actual request context. When using aws:VpcSourceIp, combine it with a VPC or endpoint identifier to avoid ambiguity caused by overlapping private ranges.

Use service-specific least privilege, endpoint/bucket/resource policies where supported and explicit workload policies. Carefully account for required AWS service-to-service calls before introducing network-based explicit denies.

### Fixed egress addresses

Cilium Egress Gateway can steer selected traffic through gateway nodes and translate it to known infrastructure IPs.

```mermaid
flowchart LR
  G[GitLab Pods] --> E1[Egress A]
  J[Jenkins Pods] --> E2[Egress B]
  H[Harbor Pods] --> E3[Egress C]
  E1 --> S[AWS service endpoint]
  E2 --> S
  E3 --> S
```

For public endpoints, also plan the public NAT path. For production, evaluate gateway availability, throughput, source-port exhaustion and the documented delay in applying egress policies to new Pods. An IAM/resource IP restriction should fail closed from an unapproved address. Do not rely on the Egress Gateway alone as an instantaneous isolation boundary.

## 7. Peak events: 10x scale-up

Example: a major e-commerce sale or global sports event. These figures are hypothetical, not actual event data.

- Normal: 1,000 Pods.
- Peak: 10,000 Pods.
- Target: 100 Pods per worker, excluding additional overhead for the example.
- Peak minimum: 100 workers.

![Peak scale-up flow](assets/scaling-flow.png)

### IP allocation during scaling

| AWS VPC CNI | Cilium overlay |
|---|---|
| Node starts, CNI manages ENIs and warm IP pools | Node starts, operator assigns a Pod block |
| IPs or prefixes are allocated from VPC subnets | Pod IPs allocated within assigned Pod CIDR |
| Watch EC2 API throttling, IP pool depletion and fragmentation | Watch operator readiness, Pod CIDR pool and endpoint churn |
| Larger subnets / prefix delegation / IPv6 can help | Increase non-overlapping pool or plan larger capacity |

![Illustrative peak VPC address demand](assets/peak-ip-demand.png)

| Peak resource | AWS VPC CNI | Cilium overlay |
|---|---:|---:|
| Workers | 100 | 100 |
| Application Pods | 10,000 | 10,000 |
| Lower-bound VPC IPv4 addresses | 10,100 | 100 |
| Separate overlay Pod IPs | Not applicable | 10,000 |

Both estimates exclude control planes, system Pods, extra ENI addresses, warm pools, load balancers, replacement nodes and headroom. VPC IP exhaustion happens per subnet/AZ, not just across a VPC. The three private /20 subnets in the example offer 12,273 assignable addresses in total, which provides limited peak headroom for the VPC CNI example.

### Cilium node block sizing

| Cluster Pod CIDR | Per-node allocation | Theoretical node blocks |
|---|---|---:|
| /16 | /24 | 256 |
| /15 | /24 | 512 |
| /14 | /24 | 1,024 |

Formula: 2^(node prefix - pool prefix). These counts include control-plane and other participating nodes. Reserve capacity for peak and node replacements. Larger pools must not overlap connected networks. Choose the per-node mask at design time; use supported expansion procedures rather than changing IPAM in place.

### Other bottlenecks

- CDN, WAF, ingress and load balancer connections/target registration.
- Kubernetes API server, scheduler, etcd and EndpointSlice churn.
- EC2 quotas, available capacity, image registry bandwidth and startup time.
- Cilium operator, endpoint updates, policy recalculation, eBPF map pressure and connection tracking.
- DNS, upstream service quotas, database connection limits and Kafka partition capacity.
- NAT and egress gateways. An AWS NAT Gateway IPv4 address supports up to 55,000 simultaneous connections per unique destination, identified by destination IP, port and protocol.
- Cross-AZ failures, capacity imbalance and traffic costs.

### Event readiness

| Stage | Action |
|---|---|
| Before event | Quota review, IP inventory, pre-scale nodes and replicas, reserve capacity |
| During event | HPA/KEDA plus supported node autoscaler, monitor SLOs and network capacity |
| Failure testing | Simulate AZ/node loss, endpoint churn, slow image pulls, gateway loss |
| After event | Drain and scale down safely, verify IP reclamation, review bottlenecks |

Prefer managed node groups/Karpenter as appropriate on EKS. Self-hosted node autoscaling needs a tested provider integration and a node bootstrap/removal workflow; static Terraform node counts alone are not a runtime autoscaler. Keep control-plane membership changes separate from automatic worker scaling.

## 8. Where Talos, Ubuntu and EKS fit

| | Ubuntu + kubeadm | Talos | EKS |
|---|---|---|---|
| Control plane | Customer-managed | Customer-managed | AWS-managed |
| Node management | General-purpose Linux | Immutable API-managed OS | Depends on node type |
| Network control | Flexible | Flexible | Depends on supported network mode |
| AWS integration | Install/configure | Install/configure | Native |
| Operating effort | High | Medium | Lower |
| Portability | High | High | AWS-centric |

Cilium overlay is a capability of the network model, not a Talos-specific advantage. Standard EKS can also use supported alternative CNI configurations; EKS Auto Mode has an AWS-managed networking model and should not be treated as interchangeable with standard EKS.

### Control-plane cost context

Earlier illustrative comparison used 730 hours/month and three EC2 instances at an assumed $0.045/hour each: $98.55/month for self-managed control-plane EC2 compute vs $73/month at the EKS standard support cluster rate of $0.10/hour. This is **not a Mumbai price quote**. Excludes control-plane EBS, NLB, networking, workers, engineering effort and support. Self-hosted HA is not automatically cheaper.

## 9. Proposed project configuration

Keep Terraform infrastructure OS-agnostic. Choose Ubuntu or Talos installation independently and share the platform layer.

```mermaid
flowchart TD
  TF[Common Terraform: VPC / subnets / EC2 / NLB] --> U[Ubuntu + kubeadm]
  TF --> T[Talos]
  U --> C[Common Cilium overlay]
  T --> C
  C --> S[Gateway API / observability / policies]
  S --> I[Optional AWS workload identity]
```

Proposed Cilium Helm values, not yet tested against a pinned release:

```yaml
ipam:
  mode: cluster-pool
  operator:
    clusterPoolIPv4PodCIDRList:
      - 10.244.0.0/16
    clusterPoolIPv4MaskSize: 24

routingMode: tunnel
tunnelProtocol: vxlan

hubble:
  enabled: true
```

Configure Service CIDR consistently in the OS-specific installation track. Review Cilium masquerading behavior explicitly, especially for the underlying VPC range. Ensure node security groups permit the required tunnel traffic only between authorized cluster nodes (VXLAN UDP 8472 by default). Validate the above keys against the pinned Cilium release before deployment.

### Production validation checklist

- [ ] CIDRs are unique across connected VPCs, VPNs and on-premises networks.
- [ ] Pod-to-Pod and Pod-to-Service connectivity works across nodes and AZs.
- [ ] MTU, throughput and tail latency tested against native routing.
- [ ] Pod security, namespace isolation and metadata-access restrictions verified.
- [ ] IAM roles and source-IP/VPC endpoint conditions tested with actual requests.
- [ ] Egress gateway failover and peak connection capacity tested if applicable.
- [ ] Node/Pod autoscaling, address-pool reclamation and AZ failure tested.
- [ ] Cilium, control-plane and infrastructure metrics are monitored.
- [ ] No unapproved public ingress or shared broad instance credentials.

## References

- [Project repository](https://github.com/naren4b/self-hosted-kubernetes)
- [Common Terraform networking](https://github.com/naren4b/self-hosted-kubernetes/blob/main/terraform/network.tf)
- [AWS subnet CIDR sizing](https://docs.aws.amazon.com/vpc/latest/userguide/subnet-sizing.html)
- [EC2 instance network limits](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/AvailableIpPerENI.html)
- [EC2 general-purpose instance specifications](https://docs.aws.amazon.com/ec2/latest/instancetypes/gp.html)
- [EKS node instance selection and maxPods](https://docs.aws.amazon.com/eks/latest/userguide/choosing-instance-type.html)
- [EKS VPC CNI networking](https://docs.aws.amazon.com/eks/latest/best-practices/networking.html)
- [EKS prefix delegation](https://docs.aws.amazon.com/eks/latest/best-practices/prefix-mode-linux.html)
- [EKS Auto Mode networking](https://docs.aws.amazon.com/eks/latest/userguide/auto-networking.html)
- [AWS VPC CNI IAM role](https://docs.aws.amazon.com/eks/latest/userguide/cni-iam-role.html)
- [AWS IAM network condition keys](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_condition-keys.html)
- [AWS NAT Gateway connection limits](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-working-with.html)
- [EKS scalability best practices](https://docs.aws.amazon.com/eks/latest/best-practices/scalability.html)
- [EKS pricing](https://aws.amazon.com/eks/pricing/)
- [Cilium routing](https://docs.cilium.io/en/stable/network/concepts/routing/)
- [Cilium IPAM modes](https://docs.cilium.io/en/stable/network/concepts/ipam/)
- [Cilium cluster pool sizing and overlap](https://docs.cilium.io/en/stable/network/concepts/ipam/cluster-pool/)
- [Cilium masquerading](https://docs.cilium.io/en/stable/network/concepts/masquerading/)
- [Cilium Egress Gateway](https://docs.cilium.io/en/stable/network/egress-gateway/egress-gateway/)
- [Cilium transparent encryption](https://docs.cilium.io/en/stable/security/network/encryption/)
- [Cilium performance benchmark guidance](https://docs.cilium.io/en/stable/operations/performance/benchmark/)
- [Talos AWS installation](https://docs.siderolabs.com/talos/v1.15/platform-specific-installations/cloud-platforms/aws)
- [Talos IRSA](https://docs.siderolabs.com/talos/v1.15/security/iam-roles-for-service-accounts)

---

**Status:** Discussion checkpoint only. No repositories or AWS resources were changed. All example IPs, load figures and cost assumptions are illustrative unless explicitly identified as the reviewed Terraform configuration.
