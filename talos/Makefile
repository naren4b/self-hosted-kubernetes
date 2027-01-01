.DEFAULT_GOAL := help
.NOTPARALLEL:

.PHONY: help check ami terraform bootstrap create destroy cleanup

help:
	@printf '%s\n' 'check     - Check required tools and AWS access' 'ami       - List the Talos AMI' 'terraform - Provision infrastructure and generate machine configs' 'bootstrap - Bootstrap Kubernetes and wait for all expected nodes Ready' 'create    - Run Terraform and bootstrap in sequence' 'destroy   - Review and destroy the selected cluster' 'cleanup   - Remove generated configs and plans after destroy'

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
