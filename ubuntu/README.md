# Ubuntu track

Install Kubernetes on the provisioned Ubuntu nodes.

## Prerequisites

- Common AWS infrastructure with a supported Ubuntu AMI.
- An existing EC2 key pair, trusted management CIDR and access to TCP 22. Set the generic Terraform inputs `key_pair_name`, `admin_cidr` and `admin_ports = [22]` before provisioning.
- Network access to the private Kubernetes API endpoint.

## Steps

1. Prepare and harden Ubuntu.
2. Install containerd, kubeadm, kubelet and kubectl.
3. Initialize the control plane and join additional nodes.
4. Validate the cluster.

Implementation pending. Reuse proven code from [naren4b/kubernetes](https://github.com/naren4b/kubernetes) where suitable, without changing that repository.
