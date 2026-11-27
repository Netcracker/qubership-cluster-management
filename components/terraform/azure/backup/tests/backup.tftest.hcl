mock_provider "azurerm" {
  mock_resource "azurerm_recovery_services_vault" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg/providers/Microsoft.RecoveryServices/vaults/t-s-backup" }
  }
  mock_resource "azurerm_backup_policy_vm" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg/providers/Microsoft.RecoveryServices/vaults/t-s-backup/backupPolicies/t-s-daily" }
  }
}

variables {
  environment         = "t-s"
  region              = "northeurope"
  resource_group_name = "rg"
  policies = {
    daily = { retention_daily_count = 30 }
  }
}

run "defaults" {
  assert {
    condition     = azurerm_recovery_services_vault.this.storage_mode_type == "GeoRedundant"
    error_message = "Storage is geo-redundant by default"
  }

  assert {
    condition     = azurerm_backup_policy_vm.this["daily"].policy_type == "V2" && one(azurerm_backup_policy_vm.this["daily"].retention_daily).count == 30
    error_message = "A daily V2 policy keeps the given number of daily points"
  }

  assert {
    condition     = output.policies["daily"].vault_name == "t-s-backup" && output.policies["daily"].resource_group_name == "rg"
    error_message = "The policies output is what azure/vms takes"
  }
}

run "weekly_and_monthly" {
  command = plan

  variables {
    policies = {
      w = {
        frequency = "Weekly"
        weekdays  = ["Sunday"]
        retention_weekly = {
          count    = 4
          weekdays = ["Sunday"]
        }
        retention_monthly = {
          count    = 6
          weekdays = ["Sunday"]
          weeks    = ["First"]
        }
      }
    }
  }

  assert {
    condition = (
      one(azurerm_backup_policy_vm.this["w"].backup).frequency == "Weekly" &&
      one(azurerm_backup_policy_vm.this["w"].backup).weekdays == toset(["Sunday"]) &&
      length(azurerm_backup_policy_vm.this["w"].retention_daily) == 0 &&
      one(azurerm_backup_policy_vm.this["w"].retention_weekly).count == 4 &&
      one(azurerm_backup_policy_vm.this["w"].retention_monthly).count == 6
    )
    error_message = "A weekly policy runs on its weekdays and keeps weekly and monthly points, no daily ones"
  }
}

run "weekly_without_weekdays" {
  command = plan

  variables {
    policies = { w = { frequency = "Weekly", retention_weekly = { count = 4, weekdays = ["Sunday"] } } }
  }

  expect_failures = [var.policies]
}
