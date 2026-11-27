output "domain" {
  description = "Name of the CodeArtifact domain"
  value       = aws_codeartifact_domain.this.domain
}

output "domain_owner" {
  description = "Account that owns the domain, needed by `aws codeartifact login`"
  value       = data.aws_caller_identity.current.account_id
}

output "repository_arns" {
  description = "Repository ARNs by repository name"
  value       = { for k, r in merge(aws_codeartifact_repository.base, aws_codeartifact_repository.chained) : k => r.arn }
}
