data "aws_availability_zones" "available" {
  state = "available"

  filter {
    name   = "zone-type"
    values = ["availability-zone"]
  }
}

locals {
  zones    = slice(sort(data.aws_availability_zones.available.names), 0, min(var.az_count, length(data.aws_availability_zones.available.names)))
  zone_ids = { for index, zone in local.zones : tostring(index) => zone }
  nat_zones = var.nat_gateway_mode == "per_az" ? local.zone_ids : (
    var.nat_gateway_mode == "single" ? { for key, zone in local.zone_ids : key => zone if key == "0" } : {}
  )
}

resource "aws_vpc" "cluster" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = var.cluster_name }

  lifecycle {
    precondition {
      condition     = length(local.admin_ports) == 0 || var.admin_cidr != null
      error_message = "Set a trusted admin_cidr when configuring management ports."
    }
    precondition {
      condition     = length(local.zones) == var.az_count
      error_message = "The selected region must have the requested number of availability zones."
    }
    precondition {
      condition     = var.control_plane_count == 1 || (var.az_count == 3 && var.enable_api_nlb)
      error_message = "Multiple control planes require three availability zones and the API load balancer."
    }
  }
}

resource "aws_subnet" "public" {
  for_each = local.zone_ids

  vpc_id                  = aws_vpc.cluster.id
  availability_zone       = each.value
  cidr_block              = cidrsubnet(var.vpc_cidr, 4, tonumber(each.key))
  map_public_ip_on_launch = false

  tags = { Name = "${var.cluster_name}-public-${each.value}" }
}

resource "aws_subnet" "private" {
  for_each = local.zone_ids

  vpc_id                  = aws_vpc.cluster.id
  availability_zone       = each.value
  cidr_block              = cidrsubnet(var.vpc_cidr, 4, 8 + tonumber(each.key))
  map_public_ip_on_launch = false

  tags = { Name = "${var.cluster_name}-private-${each.value}" }
}

resource "aws_internet_gateway" "cluster" {
  vpc_id = aws_vpc.cluster.id
  tags   = { Name = var.cluster_name }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.cluster.id
  tags   = { Name = "${var.cluster_name}-public" }
}

resource "aws_route" "public" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.cluster.id
}

resource "aws_route_table_association" "public" {
  for_each = local.zone_ids

  subnet_id      = aws_subnet.public[each.key].id
  route_table_id = aws_route_table.public.id
}

resource "aws_eip" "nat" {
  for_each = local.nat_zones

  domain = "vpc"
  tags   = { Name = "${var.cluster_name}-nat-${each.value}" }
}

resource "aws_nat_gateway" "cluster" {
  for_each = local.nat_zones

  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.public[each.key].id
  tags          = { Name = "${var.cluster_name}-nat-${each.value}" }

  depends_on = [aws_internet_gateway.cluster, aws_route.public]
}

resource "aws_route_table" "private" {
  for_each = local.zone_ids

  vpc_id = aws_vpc.cluster.id
  tags   = { Name = "${var.cluster_name}-private-${each.value}" }
}

resource "aws_route" "private_nat" {
  for_each = var.nat_gateway_mode == "none" ? {} : local.zone_ids

  route_table_id         = aws_route_table.private[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.cluster[var.nat_gateway_mode == "single" ? "0" : each.key].id
}

resource "aws_route_table_association" "private" {
  for_each = local.zone_ids

  subnet_id      = aws_subnet.private[each.key].id
  route_table_id = aws_route_table.private[each.key].id
}
