variable "cluster_name" {
  description = "Unique cluster name."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,19}$", var.cluster_name))
    error_message = "Use 1-20 lowercase letters, digits or hyphens, starting with a letter or digit."
  }
}

variable "ami_id" {
  description = "Reviewed, region-specific AMI ID."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^ami-([0-9a-f]{8}|[0-9a-f]{17})$", var.ami_id))
    error_message = "Provide a valid AMI ID."
  }
}

variable "vpc_cidr" {
  description = "VPC IPv4 CIDR. Must not overlap other networks."
  type        = string
  default     = "10.80.0.0/16"
  nullable    = false

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr)) && try(tonumber(split("/", var.vpc_cidr)[1]) >= 16 && tonumber(split("/", var.vpc_cidr)[1]) <= 24, false)
    error_message = "Use an IPv4 CIDR with a prefix between /16 and /24."
  }
}

variable "az_count" {
  description = "Number of availability zones."
  type        = number
  default     = 1
  nullable    = false

  validation {
    condition     = contains([1, 2, 3], var.az_count)
    error_message = "Choose 1, 2 or 3 zones."
  }
}

variable "control_plane_count" {
  description = "Number of control plane nodes."
  type        = number
  default     = 1
  nullable    = false

  validation {
    condition     = contains([1, 3, 5], var.control_plane_count)
    error_message = "Choose 1, 3 or 5 control plane nodes."
  }
}

variable "worker_count" {
  description = "Number of worker nodes."
  type        = number
  default     = 1
  nullable    = false

  validation {
    condition     = var.worker_count >= 0 && var.worker_count <= 1024 && floor(var.worker_count) == var.worker_count
    error_message = "Worker count must be an integer from 0 to 1024."
  }
}

variable "control_plane_instance_type" {
  description = "Control plane EC2 instance type."
  type        = string
  default     = "t3.medium"
  nullable    = false
}

variable "worker_instance_type" {
  description = "Worker EC2 instance type."
  type        = string
  default     = "t3.large"
  nullable    = false
}

variable "control_plane_disk_size" {
  description = "Control plane root disk size in GiB."
  type        = number
  default     = 20
  nullable    = false

  validation {
    condition     = var.control_plane_disk_size >= 8 && var.control_plane_disk_size <= 16384 && floor(var.control_plane_disk_size) == var.control_plane_disk_size
    error_message = "Use an integer from 8 to 16384 GiB."
  }
}

variable "worker_disk_size" {
  description = "Worker root disk size in GiB."
  type        = number
  default     = 50
  nullable    = false

  validation {
    condition     = var.worker_disk_size >= 8 && var.worker_disk_size <= 16384 && floor(var.worker_disk_size) == var.worker_disk_size
    error_message = "Use an integer from 8 to 16384 GiB."
  }
}

variable "enable_public_ip" {
  description = "Default node placement in public subnets with public IPs."
  type        = bool
  default     = false
  nullable    = false
}

variable "worker_enable_public_ip" {
  description = "Override public IP and subnet selection for workers. Null inherits enable_public_ip."
  type        = bool
  default     = null
}

variable "nat_gateway_mode" {
  description = "Private subnet internet egress: none, single or per_az."
  type        = string
  default     = "none"
  nullable    = false

  validation {
    condition     = contains(["none", "single", "per_az"], var.nat_gateway_mode)
    error_message = "Choose none, single or per_az."
  }
}

variable "enable_api_nlb" {
  description = "Create an internal Network Load Balancer for the Kubernetes API."
  type        = bool
  default     = true
  nullable    = false
}

variable "admin_cidr" {
  description = "Trusted IPv4 CIDR for remote management. Null disables admin ingress."
  type        = string
  default     = null

  validation {
    condition     = var.admin_cidr == null ? true : (can(cidrnetmask(var.admin_cidr)) && try(tonumber(split("/", var.admin_cidr)[1]) > 0, false))
    error_message = "Use a trusted IPv4 CIDR, not 0.0.0.0/0."
  }
}

variable "control_plane_instance_profile" {
  description = "Optional existing IAM instance profile for control plane nodes."
  type        = string
  default     = null
}

variable "worker_instance_profile" {
  description = "Optional existing IAM instance profile for workers."
  type        = string
  default     = null
}

variable "metadata_hop_limit" {
  description = "IMDSv2 response hop limit. Keep 1 unless a reviewed integration needs 2."
  type        = number
  default     = 1
  nullable    = false

  validation {
    condition     = contains([1, 2], var.metadata_hop_limit)
    error_message = "Choose 1 or 2."
  }
}

variable "admin_ports" {
  description = "TCP management ports from admin_cidr. Empty disables management ingress."
  type        = set(number)
  default     = []
  nullable    = false

  validation {
    condition     = alltrue([for port in var.admin_ports : try(port >= 1 && port <= 65535 && floor(port) == port && port != 6443, false)])
    error_message = "Use whole TCP port numbers from 1 to 65535, excluding 6443 (managed separately)."
  }
}

variable "key_pair_name" {
  description = "Optional existing EC2 key pair name."
  type        = string
  default     = null
}

variable "enable_instance_connect_endpoint" {
  description = "Create an IAM-authorized TCP endpoint for worker management."
  type        = bool
  default     = false
  nullable    = false
}

variable "instance_connect_management_port" {
  description = "Single TCP management port allowed from the endpoint to workers."
  type        = number
  default     = null

  validation {
    condition     = var.instance_connect_management_port == null ? true : contains([22, 3389], var.instance_connect_management_port)
    error_message = "EICE supports TCP 22 (SSH) or 3389 (RDP)."
  }
}

variable "provision_nodes" {
  description = "Create EC2 nodes. Disable only for initial network and API endpoint provisioning."
  type        = bool
  default     = true
  nullable    = false
}

variable "control_plane_user_data" {
  description = "Optional initial configuration for control plane EC2 nodes."
  type        = string
  sensitive   = true
  default     = null
}

variable "worker_user_data" {
  description = "Optional initial configuration for worker EC2 nodes."
  type        = string
  sensitive   = true
  default     = null
}

variable "allow_direct_api_admin" {
  description = "Allow the trusted admin CIDR to access the control plane API directly even with an internal load balancer."
  type        = bool
  default     = false
  nullable    = false
}
