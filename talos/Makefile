.DEFAULT_GOAL := help
.NOTPARALLEL:

.PHONY: help check ami terraform bootstrap

help:
	@printf '%s\n' 'check     - Check required tools and AWS access' 'ami       - List the Talos AMI' 'terraform - Provision infrastructure and generate machine configs' 'bootstrap - Bootstrap Kubernetes and verify access'

check:
	bash install.sh check

ami:
	bash install.sh ami

terraform:
	bash install.sh provision

bootstrap:
	bash install.sh bootstrap-cluster
