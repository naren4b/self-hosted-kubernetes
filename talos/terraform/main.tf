terraform {
  required_version = ">= 1.5.0, < 2.0.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project = "self-hosted-kubernetes"
      Cluster = var.cluster_name
      OS      = "talos"
    }
  }
}

# Test-only guard: resolve the exact official baseline before provisioning.
data "aws_ami" "os_upgrade_baseline" {
  owners = ["540036508848"]

  filter {
    name   = "image-id"
    values = [var.ami_id]
  }

  filter {
    name   = "name"
    values = ["talos-v1.14.8-${var.region}-amd64"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

locals {
  machine_config_dir = var.machine_config_dir != null ? var.machine_config_dir : "${path.root}/../.local/aws-userdata"
}

module "infrastructure" {
  source = "../../terraform"

  cluster_name                   = var.cluster_name
  ami_id                         = data.aws_ami.os_upgrade_baseline.id
  vpc_cidr                       = var.vpc_cidr
  az_count                       = var.az_count
  control_plane_count            = var.control_plane_count
  worker_count                   = var.worker_count
  control_plane_instance_type    = var.control_plane_instance_type
  worker_instance_type           = var.worker_instance_type
  control_plane_disk_size        = var.control_plane_disk_size
  worker_disk_size               = var.worker_disk_size
  enable_public_ip               = var.enable_public_ip
  worker_enable_public_ip        = var.worker_enable_public_ip
  nat_gateway_mode               = var.nat_gateway_mode
  enable_api_nlb                 = var.enable_api_nlb
  admin_cidr                     = var.admin_cidr
  control_plane_instance_profile = var.control_plane_instance_profile
  worker_instance_profile        = var.worker_instance_profile
  metadata_hop_limit             = var.metadata_hop_limit
  admin_ports                    = var.admin_cidr == null ? [] : var.admin_ports
  key_pair_name                  = null
  provision_nodes                = var.provision_nodes
  control_plane_user_data        = var.provision_nodes ? sensitive(file("${local.machine_config_dir}/controlplane.yaml")) : null
  worker_user_data               = var.provision_nodes && var.worker_count > 0 ? sensitive(file("${local.machine_config_dir}/worker.yaml")) : null
  allow_direct_api_admin         = var.enable_public_ip
}
