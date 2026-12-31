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
      OS      = "ubuntu"
    }
  }
}

module "infrastructure" {
  source = "../../terraform"

  cluster_name                     = var.cluster_name
  ami_id                           = var.ami_id
  vpc_cidr                         = var.vpc_cidr
  az_count                         = var.az_count
  control_plane_count              = var.control_plane_count
  worker_count                     = var.worker_count
  control_plane_instance_type      = var.control_plane_instance_type
  worker_instance_type             = var.worker_instance_type
  control_plane_disk_size          = var.control_plane_disk_size
  worker_disk_size                 = var.worker_disk_size
  enable_public_ip                 = var.enable_public_ip
  worker_enable_public_ip          = var.worker_enable_public_ip
  nat_gateway_mode                 = var.nat_gateway_mode
  enable_api_nlb                   = var.enable_api_nlb
  admin_cidr                       = var.admin_cidr
  control_plane_instance_profile   = var.control_plane_instance_profile
  worker_instance_profile          = var.worker_instance_profile
  metadata_hop_limit               = var.metadata_hop_limit
  admin_ports                      = var.admin_cidr == null ? [] : var.admin_ports
  key_pair_name                    = var.key_pair_name
  enable_instance_connect_endpoint = var.enable_instance_connect_endpoint
  instance_connect_management_port = var.instance_connect_management_port
}
