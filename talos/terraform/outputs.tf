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

output "instance_connect_endpoint_id" {
  value = module.infrastructure.instance_connect_endpoint_id
}

output "instance_connect_management_port" {
  value = module.infrastructure.instance_connect_management_port
}
