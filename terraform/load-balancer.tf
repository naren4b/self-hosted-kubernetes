resource "aws_lb" "api" {
  count = var.enable_api_nlb ? 1 : 0

  name                             = "${var.cluster_name}-api"
  internal                         = true
  load_balancer_type               = "network"
  subnets                          = values(aws_subnet.private)[*].id
  security_groups                  = [aws_security_group.api[0].id]
  enable_cross_zone_load_balancing = true
}

resource "aws_lb_target_group" "api" {
  count = var.enable_api_nlb ? 1 : 0

  name        = "${var.cluster_name}-api"
  port        = 6443
  protocol    = "TCP"
  target_type = "instance"
  vpc_id      = aws_vpc.cluster.id

  health_check {
    protocol = "TCP"
    port     = "traffic-port"
  }
}

resource "aws_lb_listener" "api" {
  count = var.enable_api_nlb ? 1 : 0

  load_balancer_arn = aws_lb.api[0].arn
  port              = 6443
  protocol          = "TCP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api[0].arn
  }
}

resource "aws_lb_target_group_attachment" "api" {
  for_each = var.enable_api_nlb ? { for key, node in local.nodes : key => node if node.role == "control-plane" } : {}

  target_group_arn = aws_lb_target_group.api[0].arn
  target_id        = aws_instance.node[each.key].id
  port             = 6443
}
