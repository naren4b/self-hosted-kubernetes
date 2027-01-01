variable "region" {
  description = "AWS commercial region for OIDC discovery."
  type        = string
}

variable "cluster_name" {
  description = "Unique cluster identity and dedicated Terraform workspace name."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,47}$", var.cluster_name))
    error_message = "Use a lowercase cluster name of up to 48 letters, digits and hyphens."
  }
}

variable "oidc_bucket_name" {
  description = "Dedicated, globally unique S3 bucket for public OIDC metadata only."
  type        = string
}

variable "jwks_path" {
  description = "Path to the generated PUBLIC JWKS JSON file. Never use a private key file."
  type        = string
}

variable "create_signing_key_secret" {
  description = "Create an optional Secrets Manager container for the externally generated signing key. Charges may apply."
  type        = bool
  default     = true
}

variable "service_account_roles" {
  description = "Map of IAM role suffixes to one exact Kubernetes service account and its permissions."
  type = map(object({
    namespace       = string
    service_account = string
    policy_json     = string
  }))
  default = {}

  validation {
    condition = alltrue([
      for name, role in var.service_account_roles :
      can(regex("^[a-zA-Z0-9+=,.@_-]+$", name)) &&
      can(regex("^[a-z0-9]([-a-z0-9]*[a-z0-9])?$", role.namespace)) &&
      can(regex("^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$", role.service_account)) &&
      can(jsondecode(role.policy_json))
    ])
    error_message = "Supply valid IAM role suffixes, exact Kubernetes names, and JSON policies (no wildcard identities)."
  }
}
