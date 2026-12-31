output "vpc_id" {
  value = module.infrastructure.vpc_id
}

output "public_subnet_ids" {
  value = module.infrastructure.public_subnet_ids
}

output "private_subnet_ids" {
  value = module.infrastructure.private_subnet_ids
}

output "node_security_group_ids" {
  value = module.infrastructure.node_security_group_ids
}

output "kubernetes_api_endpoint" {
  value = module.infrastructure.kubernetes_api_endpoint
}

output "nodes" {
  value = module.infrastructure.nodes
}

output "cluster_name" {
  value = var.cluster_name
}
