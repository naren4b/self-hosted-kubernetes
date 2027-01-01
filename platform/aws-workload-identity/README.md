# AWS workload identity (OIDC / IRSA)

Optional platform capability for self-hosted Kubernetes on AWS, independent of the node OS. Follows the [Talos v1.15 IRSA guide](https://docs.siderolabs.com/talos/v1.15/security/iam-roles-for-service-accounts).

~~~mermaid
flowchart TD
    A[Generate per-cluster signing key] --> B[Public JWKS]
    B --> C[S3 HTTPS OIDC discovery]
    C --> D[IAM OIDC provider]
    A --> E[Kubernetes API server signing key]
    E --> F[Pod projected service account token]
    F --> G[AWS STS]
    D -->|Verify token| G
    H[Exact IAM service account trust] --> G
    G --> I[Temporary AWS credentials]
~~~

## Prerequisites

- A fresh or disposable Kubernetes cluster, Terraform 1.5+, AWS CLI, Python 3, OpenSSL, curl, kubectl and Helm.
- AWS permissions for the dedicated S3 bucket, IAM OIDC provider, roles and optional Secrets Manager secret.
- A unique issuer bucket and workspace per cluster. This example uses AWS commercial regions.
- An approved public OIDC metadata endpoint. Account/organization S3 Block Public Access may prevent this pattern. Stop and use an approved HTTPS serving design if so. Do not disable account-level protections.
- Cluster nodes need access to AWS STS and the required AWS service endpoints. Restrict access to instance-role credentials from Pods.

This is an optional, unvalidated lab workflow. Do not run it on an existing production cluster without a planned service account issuer/key migration.

## 1. Generate the cluster identity

From this directory:

~~~bash
export CLUSTER_NAME=example-cluster
python3 generate-key.py ".local/$CLUSTER_NAME"
cp terraform/terraform.tfvars.example ".local/$CLUSTER_NAME/terraform.tfvars"
~~~

Edit the copied tfvars: cluster_name must match CLUSTER_NAME, bucket name must be globally unique, jwks_path must point to the new public file relative to terraform/, and each role policy must be scoped to the intended AWS resources. For the example role, use a separate existing private S3 bucket and test object. Use an empty roles map if only deploying the issuer.

The generator creates sa.key (private), sa.pub and jwks.json once and refuses to overwrite an existing directory. Keep all three from the same generation. Do not commit them or regenerate the key for every Terraform run.

## 2. Provision common AWS resources

~~~bash
cd terraform
terraform init
terraform workspace new "$CLUSTER_NAME"  # once per cluster
# On later runs: terraform workspace select "$CLUSTER_NAME"
terraform plan -var-file="../.local/$CLUSTER_NAME/terraform.tfvars" \
  -out="../.local/$CLUSTER_NAME/irsa.tfplan"
# Review before applying.
terraform apply "../.local/$CLUSTER_NAME/irsa.tfplan"

export ISSUER_URL="$(terraform output -raw issuer_url)"
export ROLE_ARN="$(terraform output -json role_arns | python3 -c \
  'import sys,json; print(json.load(sys.stdin)["s3-reader"])')"
curl -fsS "$ISSUER_URL/.well-known/openid-configuration"
curl -fsS "$ISSUER_URL/keys.json"
~~~

The role output above assumes the sample s3-reader role was created; omit it if only creating the issuer.

The configuration publishes exactly two public objects over HTTPS; public ACLs remain blocked. No workload data belongs in the issuer bucket. The IAM trust policy locks both audience and subject to the exact configured service account. The same Terraform code is used by both OS tracks, but every cluster has its own signing key, issuer, roles and state. Protect the Terraform workspace state and do not reuse it across clusters.

If create_signing_key_secret is enabled, optionally upload the raw PEM separately from Terraform:

~~~bash
export SECRET_ARN="$(terraform output -raw signing_key_secret_arn)"
aws secretsmanager put-secret-value --secret-id "$SECRET_ARN" \
  --secret-string "file://../.local/$CLUSTER_NAME/sa.key"
~~~

Unlike the upstream Terraform example, the private key is never an input to Terraform or a Terraform-managed secret value. Secrets Manager storage and S3 requests/storage can incur charges. The role does not receive access to the signing key. Back up the key securely, and retain the issuer and key throughout the cluster lifetime.

## 3. Configure the selected Kubernetes control plane

### Talos

From terraform/ after obtaining the issuer URL, generate a local secret patch. Keep TALOSCONFIG, endpoint and node selection explicit for the intended cluster.

~~~bash
umask 077
PATCH="../.local/$CLUSTER_NAME/issuer-patch.yaml"
{
  printf 'apiVersion: v1alpha1\nkind: KubeServiceAccountConfig\nissuer:\n  issuerURL: %s\n  privateKey: |\n' "$ISSUER_URL"
  sed 's/^/    /' "../.local/$CLUSTER_NAME/sa.key"
} > "$PATCH"

# Set the reachable endpoint and target control-plane IP from the Talos setup.
talosctl --endpoints "$TALOS_ENDPOINT" --nodes "$CONTROL_PLANE_IP" \
  patch machineconfig --patch "@$PATCH"
~~~

This follows the upstream issuer and PEM signing key configuration. The API server can restart. In HA, apply consistently to each control plane and verify the API becomes healthy between updates. On a cluster with existing workloads, changing the issuer or signing key can invalidate tokens; preserve accepted issuer/key material and plan rotation before any change. For a new cluster, prefer designing the issuer at creation; never put the signing key into public files or an unprotected bootstrap mechanism.

### Ubuntu + kubeadm

For a fresh cluster, provide the same cluster-specific sa.key and sa.pub on every control plane through your secure provisioning process, at /etc/kubernetes/pki/sa.key and /etc/kubernetes/pki/sa.pub. The private file must remain root-owned and restricted. Use the existing kubeadm shared PKI workflow, then configure the issuer in the kubeadm v1beta4 ClusterConfiguration:

~~~yaml
apiVersion: kubeadm.k8s.io/v1beta4
kind: ClusterConfiguration
apiServer:
  extraArgs:
    - name: service-account-issuer
      value: https://s3.REGION.amazonaws.com/BUCKET
    - name: service-account-signing-key-file
      value: /etc/kubernetes/pki/sa.key
    - name: service-account-key-file
      value: /etc/kubernetes/pki/sa.pub
~~~

Replace the issuer with terraform output exactly. Merge with existing kubeadm configuration before init; preserve the controller manager signing key configuration and shared keys across control planes. For an existing kubeadm cluster, follow the upstream reconfiguration and token migration process rather than blindly replacing PKI or static manifests.

## 4. Install common cluster components

Use the cluster's existing cert-manager if it is already installed. Review and pin compatible Helm chart versions before installation.

~~~bash
helm repo add jetstack https://charts.jetstack.io
helm repo add jkroepke https://jkroepke.github.io/helm-charts/
helm repo update

# Select and set CERT_MANAGER_VERSION and WEBHOOK_VERSION from reviewed releases.
helm upgrade --install cert-manager jetstack/cert-manager \
  --namespace cert-manager --create-namespace \
  --version "$CERT_MANAGER_VERSION" --set crds.enabled=true --wait

helm upgrade --install amazon-eks-pod-identity-webhook \
  jkroepke/amazon-eks-pod-identity-webhook --namespace kube-system \
  --version "$WEBHOOK_VERSION" --set "config.defaultAwsRegion=$AWS_REGION" --wait
~~~

This webhook is the self-hosted IRSA token injection mechanism, not the EKS Pod Identity Agent/association service. AWS_REGION must match the chosen region. TLS and webhook readiness must be checked before testing.

## 5. Test workload identity

Use the example roles from tfvars, an existing private object named allowed.txt and a second existing object named denied.txt in the same test bucket. Select a reviewed AWS CLI image tag and set AWS_CLI_IMAGE before running. No long-lived access keys should be injected.

~~~bash
kubectl create namespace irsa-demo --dry-run=client -o yaml | kubectl apply -f -
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: ServiceAccount
metadata:
  name: s3-reader
  namespace: irsa-demo
  annotations:
    eks.amazonaws.com/role-arn: "$ROLE_ARN"
    eks.amazonaws.com/sts-regional-endpoints: "true"
    eks.amazonaws.com/token-expiration: "3600"
---
apiVersion: v1
kind: Pod
metadata:
  name: aws-cli
  namespace: irsa-demo
spec:
  serviceAccountName: s3-reader
  containers:
    - name: aws-cli
      image: "$AWS_CLI_IMAGE"
      command: ["sleep", "3600"]
      env:
        - name: AWS_EC2_METADATA_DISABLED
          value: "true"
EOF

kubectl wait -n irsa-demo --for=condition=Ready pod/aws-cli --timeout=180s
kubectl exec -n irsa-demo aws-cli -- aws sts get-caller-identity
kubectl exec -n irsa-demo aws-cli -- aws s3api get-object \
  --bucket "$TEST_BUCKET" --key allowed.txt /tmp/allowed.txt
kubectl exec -n irsa-demo aws-cli -- aws s3api get-object \
  --bucket "$TEST_BUCKET" --key denied.txt /tmp/denied.txt
~~~

Expected: the STS identity is the configured assumed role, allowed.txt can be read, and denied.txt returns AccessDenied. Verify a mismatched service account cannot assume the role. Metadata is disabled in this test to avoid silently falling back to EC2 credentials; enforce node metadata isolation separately. Do not print tokens or private keys in logs.

## 6. Cleanup

Remove test workloads. Do not delete the issuer, key or IAM roles while other Pods still depend on them. After decommissioning or migrating the cluster/workloads, use the same Terraform workspace and tfvars:

~~~bash
terraform workspace select "$CLUSTER_NAME"
terraform plan -destroy -var-file="../.local/$CLUSTER_NAME/terraform.tfvars" \
  -out="../.local/$CLUSTER_NAME/irsa-destroy.tfplan"
# Review; only then apply the saved destroy plan.
terraform apply "../.local/$CLUSTER_NAME/irsa-destroy.tfplan"
terraform state list
~~~

Secrets Manager schedules deletion using the recovery window. Verify the S3 issuer and IAM resources are removed; retain protected state and keys as required by recovery policy.

## References

- [Talos IRSA setup](https://docs.siderolabs.com/talos/v1.15/security/iam-roles-for-service-accounts)
- [Kubernetes service account token projection](https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/)
- [Kubeadm control plane configuration](https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/control-plane-flags/)
- [AWS IRSA](https://docs.aws.amazon.com/eks/latest/userguide/iam-roles-for-service-accounts.html)
- [S3 Block Public Access](https://docs.aws.amazon.com/AmazonS3/latest/userguide/configuring-block-public-access-bucket.html)

Status: local key generation, OpenSSL signature verification, public JWKS fields, unique keys across clusters, permissions and overwrite protection passed. Terraform CLI was unavailable in the review environment, so fmt/validate/plan, AWS apply, Kubernetes issuer configuration and workload tests are still pending.
