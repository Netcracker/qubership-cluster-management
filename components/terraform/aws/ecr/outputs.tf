output "repository_urls" {
  description = "Repository URLs by repository name, for example the image prefix of a Helm value"
  value       = { for k, r in aws_ecr_repository.this : k => r.repository_url }
}

output "repository_arns" {
  description = "Repository ARNs by repository name"
  value       = { for k, r in aws_ecr_repository.this : k => r.arn }
}
