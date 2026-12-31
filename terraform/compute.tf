locals {
  nodes = var.provision_nodes ? merge(
    { for index in range(var.control_plane_count) : "control-plane-${index + 1}" => {
      role             = "control-plane"
      index            = index
      instance_type    = var.control_plane_instance_type
      disk_size        = var.control_plane_disk_size
      instance_profile = var.control_plane_instance_profile
      public_ip        = var.enable_public_ip
    } },
    { for index in range(var.worker_count) : "worker-${index + 1}" => {
      role             = "worker"
      index            = index
      instance_type    = var.worker_instance_type
      disk_size        = var.worker_disk_size
      instance_profile = var.worker_instance_profile
      public_ip        = coalesce(var.worker_enable_public_ip, var.enable_public_ip)
    } }
  ) : {}
}

resource "aws_instance" "node" {
  for_each = local.nodes

  ami                         = var.ami_id
  instance_type               = each.value.instance_type
  subnet_id                   = each.value.public_ip ? aws_subnet.public[tostring(each.value.index % var.az_count)].id : aws_subnet.private[tostring(each.value.index % var.az_count)].id
  associate_public_ip_address = each.value.public_ip
  vpc_security_group_ids      = [aws_security_group.node[each.value.role].id]
  key_name                    = var.key_pair_name
  iam_instance_profile        = each.value.instance_profile
  user_data                   = each.value.role == "control-plane" ? var.control_plane_user_data : var.worker_user_data
  user_data_replace_on_change = (each.value.role == "control-plane" ? var.control_plane_user_data : var.worker_user_data) != null

  root_block_device {
    volume_type           = "gp3"
    volume_size           = each.value.disk_size
    encrypted             = true
    delete_on_termination = true
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = var.metadata_hop_limit
    instance_metadata_tags      = "disabled"
  }

  tags = {
    Name = "${var.cluster_name}-${each.key}"
    Role = each.value.role
  }

  volume_tags = {
    Name = "${var.cluster_name}-${each.key}-root"
    Role = each.value.role
  }

  depends_on = [aws_route_table_association.public, aws_route_table_association.private, aws_route.public, aws_route.private_nat]
}
