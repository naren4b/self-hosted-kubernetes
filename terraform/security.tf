locals {
  node_roles = toset(["control-plane", "worker"])
  mesh_rules = {
    for pair in setproduct(local.node_roles, local.node_roles) :
    "${pair[0]}-from-${pair[1]}" => { target = pair[0], source = pair[1] }
  }
  # Keep the original role-only rule keys for the first port to preserve state.
  admin_ports = var.admin_ports != null ? var.admin_ports : (
    var.node_os == null || var.admin_cidr == null ? toset([]) : toset([var.node_os == "ubuntu" ? 22 : 50000])
  )
  primary_admin_port = try(tonumber(sort([for port in local.admin_ports : tostring(port)])[0]), null)
  admin_rules = {
    for pair in setproduct(local.node_roles, local.admin_ports) :
    (tonumber(pair[1]) == local.primary_admin_port ? pair[0] : "${pair[0]}-${pair[1]}") => { role = pair[0], port = tonumber(pair[1]) }
  }
}

resource "aws_security_group" "node" {
  for_each = local.node_roles

  name        = "${var.cluster_name}-${each.key}"
  description = "Kubernetes ${each.key} nodes"
  vpc_id      = aws_vpc.cluster.id
}

# Allow node traffic only between the two cluster security groups.
resource "aws_vpc_security_group_ingress_rule" "mesh" {
  for_each = local.mesh_rules

  security_group_id            = aws_security_group.node[each.value.target].id
  referenced_security_group_id = aws_security_group.node[each.value.source].id
  ip_protocol                  = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "admin" {
  for_each = var.admin_cidr == null ? {} : local.admin_rules

  security_group_id = aws_security_group.node[each.value.role].id
  cidr_ipv4         = var.admin_cidr
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
}

resource "aws_vpc_security_group_ingress_rule" "direct_api" {
  count = !var.enable_api_nlb && var.admin_cidr != null ? 1 : 0

  security_group_id = aws_security_group.node["control-plane"].id
  cidr_ipv4         = var.admin_cidr
  ip_protocol       = "tcp"
  from_port         = 6443
  to_port           = 6443
}

# Egress supports OS updates and image pulls. Restrict after integrations are known.
resource "aws_vpc_security_group_egress_rule" "node" {
  for_each = local.node_roles

  security_group_id = aws_security_group.node[each.key].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_security_group" "api" {
  count = var.enable_api_nlb ? 1 : 0

  name        = "${var.cluster_name}-api"
  description = "Internal Kubernetes API load balancer"
  vpc_id      = aws_vpc.cluster.id
}

resource "aws_vpc_security_group_ingress_rule" "api_nodes" {
  for_each = var.enable_api_nlb ? local.node_roles : toset([])

  security_group_id            = aws_security_group.api[0].id
  referenced_security_group_id = aws_security_group.node[each.key].id
  ip_protocol                  = "tcp"
  from_port                    = 6443
  to_port                      = 6443
}

resource "aws_vpc_security_group_ingress_rule" "api_admin" {
  count = var.enable_api_nlb && var.admin_cidr != null ? 1 : 0

  security_group_id = aws_security_group.api[0].id
  cidr_ipv4         = var.admin_cidr
  ip_protocol       = "tcp"
  from_port         = 6443
  to_port           = 6443
}

resource "aws_vpc_security_group_egress_rule" "api" {
  count = var.enable_api_nlb ? 1 : 0

  security_group_id            = aws_security_group.api[0].id
  referenced_security_group_id = aws_security_group.node["control-plane"].id
  ip_protocol                  = "tcp"
  from_port                    = 6443
  to_port                      = 6443
}

resource "aws_vpc_security_group_ingress_rule" "api_targets" {
  count = var.enable_api_nlb ? 1 : 0

  security_group_id            = aws_security_group.node["control-plane"].id
  referenced_security_group_id = aws_security_group.api[0].id
  ip_protocol                  = "tcp"
  from_port                    = 6443
  to_port                      = 6443
}
