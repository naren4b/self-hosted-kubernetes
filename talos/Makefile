.DEFAULT_GOAL := help
.NOTPARALLEL:

.PHONY: help check ami terraform bootstrap create destroy cleanup scale-workers upgrade-os upgrade-k8s cert-status renew-kubeconfig

export NODE TARGET_VERSION OS_IMAGE K8S_UPGRADE_ENDPOINT

help:
	@printf '%s\n' 'check     - Check required tools and AWS access' 'ami       - List the Talos AMI' 'terraform - Provision infrastructure and generate machine configs' 'bootstrap - Bootstrap Kubernetes, install CNI and wait for readiness' 'create    - Run Terraform and bootstrap in sequence' 'destroy   - Review and destroy the selected cluster' 'cleanup   - Remove generated configs and plans after destroy' 'scale-workers - Apply one reviewed worker count change' 'upgrade-os - Upgrade one Talos node (NODE, TARGET_VERSION)' 'upgrade-k8s - Upgrade Kubernetes (TARGET_VERSION)' 'cert-status - Check Kubernetes certificate expiry' 'renew-kubeconfig - Renew local administrator certificate'

check:
	bash install.sh check

ami:
	bash install.sh ami

terraform:
	bash install.sh provision

bootstrap:
	bash install.sh bootstrap-cluster

create: terraform bootstrap

destroy:
	bash install.sh destroy

cleanup:
	bash install.sh cleanup

scale-workers upgrade-os upgrade-k8s cert-status renew-kubeconfig:
	bash day2.sh $@
