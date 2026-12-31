output "vpc_id" {
  value = aws_vpc.cluster.id
}

output "public_subnet_ids" {
  value = { for key, subnet in aws_subnet.public : subnet.availability_zone => subnet.id }
}

output "private_subnet_ids" {
  value = { for key, subnet in aws_subnet.private : subnet.availability_zone => subnet.id }
}

output "node_security_group_ids" {
  value = { for role, group in aws_security_group.node : role => group.id }
}

output "kubernetes_api_endpoint" {
  description = "Private endpoint to use when bootstrapping the cluster."
  value       = var.enable_api_nlb ? "https://${aws_lb.api[0].dns_name}:6443" : try("https://${aws_instance.node["control-plane-1"].private_ip}:6443", null)
}

output "nodes" {
  description = "Node inventory for the next installation step."
  value = { for name, node in aws_instance.node : name => {
    id         = node.id
    role       = local.nodes[name].role
    az         = node.availability_zone
    private_ip = node.private_ip
    public_ip  = node.public_ip
  } }
}

output "instance_connect_endpoint_id" {
  description = "Optional EC2 Instance Connect Endpoint ID for worker management."
  value       = one(aws_ec2_instance_connect_endpoint.worker[*].id)
}

output "instance_connect_management_port" {
  description = "Management port of the enabled endpoint."
  value       = var.enable_instance_connect_endpoint ? var.instance_connect_management_port : null
}
