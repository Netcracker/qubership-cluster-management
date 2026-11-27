output "vault_name" {
  description = "Name of the backup vault"
  value       = aws_backup_vault.this.name
}

output "vault_arn" {
  description = "ARN of the backup vault, for example the copy target of a plan in another region"
  value       = aws_backup_vault.this.arn
}

output "kms_key_arn" {
  description = "ARN of the KMS key that encrypts the vault"
  value       = aws_kms_key.vault.arn
}

output "role_arn" {
  description = "ARN of the IAM role that AWS Backup assumes"
  value       = aws_iam_role.backup.arn
}

output "plan_ids" {
  description = "IDs of the backup plans, by plan name"
  value       = { for k, p in aws_backup_plan.this : k => p.id }
}
