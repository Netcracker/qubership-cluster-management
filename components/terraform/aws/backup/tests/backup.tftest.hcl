mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:us-east-1:000000000000:key/k", key_id = "k" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::000000000000:role/t-s-backup" }
  }
}

variables {
  environment = "t-s"
  plans = {
    daily = {
      rules = { daily = { schedule = "cron(0 3 * * ? *)", delete_after_days = 35 } }
    }
  }
}

run "defaults" {
  assert {
    condition     = aws_kms_key.vault.enable_key_rotation && aws_kms_key.vault.deletion_window_in_days == 30
    error_message = "The vault key rotates and keeps the longest deletion window"
  }

  assert {
    condition     = length(aws_backup_vault_lock_configuration.this) == 0 && !aws_backup_vault.this.force_destroy
    error_message = "No lock and no force_destroy by default"
  }

  assert {
    condition     = one(aws_backup_selection.this["daily"].selection_tag).key == "backup-plan" && one(aws_backup_selection.this["daily"].selection_tag).value == "daily"
    error_message = "The selection takes the resources tagged with the plan name"
  }

  assert {
    condition     = length(aws_iam_role_policy_attachment.backup) == 2
    error_message = "The role gets the backup and the restore policy"
  }
}

run "lock_and_copy" {
  variables {
    vault_lock    = { min_retention_days = 7, max_retention_days = 365 }
    force_destroy = true
    plans = {
      weekly = {
        rules = {
          weekly = {
            schedule                = "cron(0 4 ? * SUN *)"
            cold_storage_after_days = 30
            delete_after_days       = 120
            copy_to_vault_arn       = "arn:aws:backup:us-west-2:000000000000:backup-vault:dr"
          }
        }
      }
    }
  }

  assert {
    condition     = length(aws_backup_vault_lock_configuration.this) == 1 && aws_backup_vault.this.force_destroy
    error_message = "The lock and force_destroy follow their vars"
  }

  assert {
    condition     = length([for r in aws_backup_plan.this["weekly"].rule : r if length(r.copy_action) == 1]) == 1
    error_message = "A rule with copy_to_vault_arn copies"
  }
}

run "cold_storage_too_short" {
  command = plan

  variables {
    plans = {
      p = { rules = { r = { schedule = "cron(0 3 * * ? *)", cold_storage_after_days = 30, delete_after_days = 60 } } }
    }
  }

  expect_failures = [var.plans]
}

run "schedule_not_cron" {
  command = plan

  variables {
    plans = { p = { rules = { r = { schedule = "daily", delete_after_days = 35 } } } }
  }

  expect_failures = [var.plans]
}
