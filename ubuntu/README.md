# Ubuntu track

Install Kubernetes on the provisioned Ubuntu nodes.

## Prerequisites

- AWS CLI, Terraform and a supported Ubuntu AMI.
- An existing EC2 key pair, trusted management CIDR and access to TCP 22. Set the overlay inputs `key_pair_name` and `admin_cidr` before provisioning. SSH port 22 is the overlay default.
- Network access to the private Kubernetes API endpoint.

## Steps

1. [Provision AWS infrastructure](terraform/).
2. Prepare and harden Ubuntu.
3. Install containerd, kubeadm, kubelet and kubectl.
4. Initialize the control plane and join additional nodes.
5. Validate the cluster.

Implementation pending. Reuse proven code from [naren4b/kubernetes](https://github.com/naren4b/kubernetes) where suitable, without changing that repository.
