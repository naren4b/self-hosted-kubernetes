# Talos track

Configure Kubernetes on the provisioned Talos nodes.

## Prerequisites

- Common AWS infrastructure with a compatible Talos AMI.
- Version-matched `talosctl` and a trusted management path to TCP 50000. Set the generic Terraform inputs `admin_cidr` and `admin_ports = [50000]` before provisioning.
- Network access to the private Kubernetes API endpoint.

## Steps

1. Generate and protect machine secrets.
2. Apply control-plane and worker configurations.
3. Bootstrap etcd once.
4. Retrieve kubeconfig and validate the cluster.

Implementation pending. See the [Talos AWS guide](https://docs.siderolabs.com/talos/v1.15/platform-specific-installations/cloud-platforms/aws).
