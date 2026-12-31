# Talos track

## Phase 1: AWS

Use the [Talos Terraform overlay](terraform/), which calls the common module. Execute each stage separately and verify before proceeding.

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

Edit the local tfvars with your trusted admin IPv4 /32 and confirm the AMI. The overlay defaults to management port 50000. Its state is independent of Ubuntu and the former common root. For a fresh deployment, do not copy the old Terraform state or reuse old machine secrets.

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

The previous control plane was validated, then all 25 infrastructure resources were destroyed. Validate the new Terraform overlay before applying. The private worker join remains pending and requires an approved private access path. Bootstrap etcd only once per new cluster.

Do not commit live tfvars, state, plans, machine secrets or credentials.
