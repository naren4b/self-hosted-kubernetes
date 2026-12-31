# Optional IAM-authorized TCP access to workers.
resource "aws_security_group" "instance_connect_endpoint" {
  count = var.enable_instance_connect_endpoint ? 1 : 0

  name        = "${var.cluster_name}-instance-connect"
  description = "EC2 Instance Connect Endpoint for worker management"
  vpc_id      = aws_vpc.cluster.id

  lifecycle {
    precondition {
      condition     = var.instance_connect_management_port != null
      error_message = "Set instance_connect_management_port when enabling the endpoint."
    }
  }
}

resource "aws_vpc_security_group_egress_rule" "instance_connect_endpoint" {
  count = var.enable_instance_connect_endpoint ? 1 : 0

  security_group_id            = aws_security_group.instance_connect_endpoint[0].id
  referenced_security_group_id = aws_security_group.node["worker"].id
  ip_protocol                  = "tcp"
  from_port                    = var.instance_connect_management_port
  to_port                      = var.instance_connect_management_port
}

resource "aws_vpc_security_group_ingress_rule" "worker_instance_connect_endpoint" {
  count = var.enable_instance_connect_endpoint ? 1 : 0

  security_group_id            = aws_security_group.node["worker"].id
  referenced_security_group_id = aws_security_group.instance_connect_endpoint[0].id
  ip_protocol                  = "tcp"
  from_port                    = var.instance_connect_management_port
  to_port                      = var.instance_connect_management_port
}

resource "aws_ec2_instance_connect_endpoint" "worker" {
  count = var.enable_instance_connect_endpoint ? 1 : 0

  subnet_id          = aws_subnet.private["0"].id
  security_group_ids = [aws_security_group.instance_connect_endpoint[0].id]
  preserve_client_ip = false

  tags = { Name = "${var.cluster_name}-instance-connect" }
}
