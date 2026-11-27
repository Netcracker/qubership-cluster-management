data "aws_partition" "current" {}

# The vault is encrypted with its own key, rotated yearly. A deleted key stays recoverable for the deletion window.
resource "aws_kms_key" "vault" {
  description             = "AWS Backup vault ${var.environment}-backup"
  enable_key_rotation     = true
  deletion_window_in_days = var.kms_deletion_window_days
}

resource "aws_kms_alias" "vault" {
  name          = "alias/${var.environment}-backup"
  target_key_id = aws_kms_key.vault.key_id
}

resource "aws_backup_vault" "this" {
  name          = "${var.environment}-backup"
  kms_key_arn   = aws_kms_key.vault.arn
  force_destroy = var.force_destroy
}

# Governance mode only (no changeable_for_days): the lock can be removed again, so the vault can be deleted.
resource "aws_backup_vault_lock_configuration" "this" {
  count = var.vault_lock != null ? 1 : 0

  backup_vault_name  = aws_backup_vault.this.name
  min_retention_days = var.vault_lock.min_retention_days
  max_retention_days = var.vault_lock.max_retention_days
}

resource "aws_iam_role" "backup" {
  name = "${var.environment}-backup"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "backup.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "backup" {
  for_each = toset(["AWSBackupServiceRolePolicyForBackup", "AWSBackupServiceRolePolicyForRestores"])

  role       = aws_iam_role.backup.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/${each.key}"
}

resource "aws_backup_plan" "this" {
  for_each = var.plans

  name = "${var.environment}-${each.key}"

  dynamic "rule" {
    for_each = each.value.rules
    content {
      rule_name         = rule.key
      target_vault_name = aws_backup_vault.this.name
      schedule          = rule.value.schedule
      start_window      = rule.value.start_window_minutes
      completion_window = rule.value.completion_window_minutes

      lifecycle {
        cold_storage_after = rule.value.cold_storage_after_days
        delete_after       = rule.value.delete_after_days
      }

      dynamic "copy_action" {
        for_each = rule.value.copy_to_vault_arn != null ? [1] : []
        content {
          destination_vault_arn = rule.value.copy_to_vault_arn
          lifecycle {
            delete_after = coalesce(rule.value.copy_delete_after_days, rule.value.delete_after_days)
          }
        }
      }
    }
  }
}

# Resources with the tag backup-plan = <plan name>, plus the listed ARNs.
resource "aws_backup_selection" "this" {
  for_each = var.plans

  name         = "${var.environment}-${each.key}"
  plan_id      = aws_backup_plan.this[each.key].id
  iam_role_arn = aws_iam_role.backup.arn
  resources    = each.value.resource_arns

  selection_tag {
    type  = "STRINGEQUALS"
    key   = "backup-plan"
    value = each.key
  }

  depends_on = [aws_iam_role_policy_attachment.backup]
}
