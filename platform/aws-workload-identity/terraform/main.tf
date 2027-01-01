terraform {
  required_version = ">= 1.5.0, < 2.0.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project = "self-hosted-kubernetes"
      Cluster = var.cluster_name
      Purpose = "workload-identity"
    }
  }
}

locals {
  # Regional HTTPS S3 endpoint, following the Talos IRSA guide.
  issuer_hostpath = "s3.${var.region}.amazonaws.com/${var.oidc_bucket_name}"
  issuer_url      = "https://${local.issuer_hostpath}"
  jwks_input      = jsondecode(file(var.jwks_path))

  # Publish only the public RSA fields, never private key parameters.
  jwks = jsonencode({
    keys = [
      for key in local.jwks_input.keys : {
        kty = key.kty
        use = key.use
        alg = key.alg
        kid = key.kid
        n   = key.n
        e   = key.e
      }
    ]
  })

  discovery = jsonencode({
    issuer                                = local.issuer_url
    jwks_uri                              = "${local.issuer_url}/keys.json"
    authorization_endpoint                = "urn:kubernetes:programmatic_authorization"
    response_types_supported              = ["id_token"]
    subject_types_supported               = ["public"]
    id_token_signing_alg_values_supported = ["RS256"]
    claims_supported                      = ["iss", "sub", "aud", "exp"]
  })
}

resource "aws_s3_bucket" "oidc" {
  bucket        = var.oidc_bucket_name
  force_destroy = false

  lifecycle {
    precondition {
      condition     = terraform.workspace == var.cluster_name
      error_message = "Select a dedicated Terraform workspace with the exact cluster_name to isolate cluster state."
    }
  }
}

resource "aws_s3_bucket_ownership_controls" "oidc" {
  bucket = aws_s3_bucket.oidc.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "oidc" {
  bucket = aws_s3_bucket.oidc.id

  # No public ACLs. Only the two public OIDC objects are allowed by policy.
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = false
  restrict_public_buckets = false
}

resource "aws_s3_bucket_server_side_encryption_configuration" "oidc" {
  bucket = aws_s3_bucket.oidc.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_object" "jwks" {
  bucket       = aws_s3_bucket.oidc.id
  key          = "keys.json"
  content      = local.jwks
  content_type = "application/json"

  depends_on = [aws_s3_bucket_server_side_encryption_configuration.oidc, aws_s3_bucket_ownership_controls.oidc]

  lifecycle {
    precondition {
      condition = length(local.jwks_input.keys) > 0 && alltrue([
        for key in local.jwks_input.keys : key.kty == "RSA" && key.alg == "RS256" && key.use == "sig" && try(length(key.kid) > 0 && length(key.n) > 0 && length(key.e) > 0, false) && length(setintersection(toset(keys(key)), toset(["d", "p", "q", "dp", "dq", "qi", "oth"]))) == 0
      ])
      error_message = "Supply a non-empty public RSA JWKS. Private key parameters are not allowed."
    }
  }
}

resource "aws_s3_object" "discovery" {
  bucket       = aws_s3_bucket.oidc.id
  key          = ".well-known/openid-configuration"
  content      = local.discovery
  content_type = "application/json"

  depends_on = [aws_s3_bucket_server_side_encryption_configuration.oidc, aws_s3_bucket_ownership_controls.oidc]
}

resource "aws_s3_bucket_policy" "oidc" {
  bucket = aws_s3_bucket.oidc.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "PublicReadDiscoveryOnly"
        Effect    = "Allow"
        Principal = "*"
        Action    = "s3:GetObject"
        Resource = [
          "${aws_s3_bucket.oidc.arn}/${aws_s3_object.discovery.key}",
          "${aws_s3_bucket.oidc.arn}/${aws_s3_object.jwks.key}"
        ]
        Condition = {
          Bool = { "aws:SecureTransport" = "true" }
        }
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.oidc.arn, "${aws_s3_bucket.oidc.arn}/*"]
        Condition = {
          Bool = { "aws:SecureTransport" = "false" }
        }
      }
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.oidc]
}

resource "aws_iam_openid_connect_provider" "oidc" {
  url            = local.issuer_url
  client_id_list = ["sts.amazonaws.com"]

  # AWS validates the S3-hosted endpoint using its trusted CA library.
  depends_on = [aws_s3_bucket_policy.oidc]
}

# Optional private key storage. Upload its value separately to keep it
# out of Terraform state. No secret value is read or written by Terraform.
resource "aws_secretsmanager_secret" "signing_key" {
  count                   = var.create_signing_key_secret ? 1 : 0
  name                    = "self-hosted-kubernetes/${var.cluster_name}/service-account-signing-key"
  recovery_window_in_days = 7
}

resource "aws_iam_role" "workload" {
  for_each = var.service_account_roles

  name = "${var.cluster_name}-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = aws_iam_openid_connect_provider.oidc.arn }
      Condition = {
        StringEquals = {
          "${local.issuer_hostpath}:aud" = "sts.amazonaws.com"
          "${local.issuer_hostpath}:sub" = "system:serviceaccount:${each.value.namespace}:${each.value.service_account}"
        }
      }
    }]
  })

  lifecycle {
    precondition {
      condition     = length("${var.cluster_name}-${each.key}") <= 64
      error_message = "The combined cluster and role name must fit the IAM role name limit (64 characters)."
    }
  }
}

resource "aws_iam_role_policy" "workload" {
  for_each = var.service_account_roles

  name   = "workload"
  role   = aws_iam_role.workload[each.key].id
  policy = each.value.policy_json
}

output "issuer_url" {
  value = local.issuer_url
}

output "oidc_provider_arn" {
  value = aws_iam_openid_connect_provider.oidc.arn
}

output "signing_key_secret_arn" {
  value = try(aws_secretsmanager_secret.signing_key[0].arn, null)
}

output "role_arns" {
  value = { for name, role in aws_iam_role.workload : name => role.arn }
}
