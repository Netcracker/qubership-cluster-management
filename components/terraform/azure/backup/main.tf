resource "azurerm_recovery_services_vault" "this" {
  name                = "${var.environment}-backup"
  location            = var.region
  resource_group_name = var.resource_group_name
  sku                 = "Standard"
  storage_mode_type   = var.storage_mode_type
  # Soft delete is always on: the provider refuses to turn it off. Deleted backup items stay 14 days, and the vault
  # cannot be deleted until they are gone.

  tags = local.cost_tags
}

resource "azurerm_backup_policy_vm" "this" {
  for_each = var.policies

  name                           = "${var.environment}-${each.key}"
  resource_group_name            = var.resource_group_name
  recovery_vault_name            = azurerm_recovery_services_vault.this.name
  policy_type                    = "V2"
  timezone                       = "UTC"
  instant_restore_retention_days = each.value.instant_restore_retention_days

  backup {
    frequency = each.value.frequency
    time      = each.value.time
    weekdays  = each.value.frequency == "Weekly" ? each.value.weekdays : null
  }

  dynamic "retention_daily" {
    for_each = each.value.retention_daily_count != null ? [each.value.retention_daily_count] : []
    content {
      count = retention_daily.value
    }
  }

  dynamic "retention_weekly" {
    for_each = each.value.retention_weekly != null ? [each.value.retention_weekly] : []
    content {
      count    = retention_weekly.value.count
      weekdays = retention_weekly.value.weekdays
    }
  }

  dynamic "retention_monthly" {
    for_each = each.value.retention_monthly != null ? [each.value.retention_monthly] : []
    content {
      count    = retention_monthly.value.count
      weekdays = retention_monthly.value.weekdays
      weeks    = retention_monthly.value.weeks
    }
  }
}
