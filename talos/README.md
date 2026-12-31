# Talos track

## Phase 1: AWS

Use the common Terraform root and the [Talos profile](terraform/). Execute each stage separately and verify before proceeding.

### Step 1: Prerequisites

Install AWS CLI, Terraform, curl, jq, talosctl v1.15.0 and kubectl v1.38.0. Configure AWS credentials.

From the repository root:

```bash
bash talos/install.sh check
```

### Step 2: AMI

```bash
bash talos/install.sh ami
```

Select the exact stable AMI for your region and architecture. Override AWS_REGION and TALOS_VERSION for other releases.

### Step 3: Configure and plan

For a new cluster:

```bash
cp talos/terraform/terraform.tfvars.example talos/terraform/terraform.tfvars
curl -4 -fsS https://ipconfig.io/
```

Edit the local tfvars with your trusted admin IPv4 /32. New profiles use `admin_ports = [50000]`; existing profiles can retain their legacy `node_os` input. For the existing Talos deployment, move the existing root `terraform/terraform.tfvars` to `talos/terraform/terraform.tfvars` instead, without overwriting another profile. Keep the same root, backend, workspace and state. Use a separate working checkout and state for new clusters; the script refuses auto-loaded root tfvars to avoid mixing profiles.

```bash
bash talos/install.sh plan
bash talos/install.sh show
```

### Step 4: Provision

Review the [cost estimate](terraform/cost.md) and saved plan. Apply only after confirming the AWS cost and intended resource changes.

```bash
bash talos/install.sh apply
bash talos/install.sh output
```

### Step 5: Verify maintenance mode

```bash
bash talos/install.sh verify
```

This read-only check connects to the public control-plane Talos API before configuration. Verify the expected version. The first machine configuration must use a trusted maintenance certificate fingerprint from the node console. Plan secure access to the private worker before applying its configuration.

### Current status

The Phase 1 control plane is ready, etcd and the Kubernetes API are healthy, and CoreDNS and Flannel are running. The private worker configuration and join remain pending. Bootstrap etcd only once.

Do not commit live tfvars, state, plans, machine secrets or credentials.
