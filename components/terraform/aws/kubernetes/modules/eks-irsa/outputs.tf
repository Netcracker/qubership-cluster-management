output "oidc_provider_arn" {
  description = "ARN of the OIDC provider of the cluster"
  value       = local.oidc_provider_arn
}

output "role_permissions_boundaries" {
  description = "Permissions boundary ARN of each created role by short name (null without a boundary)"
  value       = { for k, r in aws_iam_role.this : k => r.permissions_boundary }
}

output "role_arns" {
  description = "Role ARNs by short name"
  value       = { for k, r in aws_iam_role.this : k => r.arn }
}
