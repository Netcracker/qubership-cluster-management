data "aws_caller_identity" "current" {}

# The domain is encrypted with its own key, rotated yearly.
resource "aws_kms_key" "domain" {
  description             = "CodeArtifact domain ${var.environment}"
  enable_key_rotation     = true
  deletion_window_in_days = var.kms_deletion_window_days
}

resource "aws_kms_alias" "domain" {
  name          = "alias/${var.environment}-codeartifact"
  target_key_id = aws_kms_key.domain.key_id
}

resource "aws_codeartifact_domain" "this" {
  domain         = var.environment
  encryption_key = aws_kms_key.domain.arn
}

locals {
  # Repositories that name upstreams are created after the others, which they may name.
  base_repositories    = { for k, r in var.repositories : k => r if length(r.upstreams) == 0 }
  chained_repositories = { for k, r in var.repositories : k => r if length(r.upstreams) > 0 }
}

resource "aws_codeartifact_repository" "base" {
  for_each = local.base_repositories

  repository  = each.key
  domain      = aws_codeartifact_domain.this.domain
  description = each.value.description

  dynamic "external_connections" {
    for_each = each.value.external_connection != null ? [each.value.external_connection] : []
    content {
      external_connection_name = external_connections.value
    }
  }
}

resource "aws_codeartifact_repository" "chained" {
  for_each = local.chained_repositories

  repository  = each.key
  domain      = aws_codeartifact_domain.this.domain
  description = each.value.description

  dynamic "upstream" {
    for_each = each.value.upstreams
    content {
      repository_name = aws_codeartifact_repository.base[upstream.value].repository
    }
  }

  dynamic "external_connections" {
    for_each = each.value.external_connection != null ? [each.value.external_connection] : []
    content {
      external_connection_name = external_connections.value
    }
  }
}

resource "aws_codeartifact_domain_permissions_policy" "read" {
  count = length(var.read_principals) > 0 ? 1 : 0

  domain = aws_codeartifact_domain.this.domain
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "Read"
      Effect    = "Allow"
      Principal = { AWS = var.read_principals }
      Action = [
        "codeartifact:GetAuthorizationToken",
        "codeartifact:GetRepositoryEndpoint",
        "codeartifact:ReadFromRepository",
        "sts:GetServiceBearerToken",
      ]
      Resource = "*"
    }]
  })
}
