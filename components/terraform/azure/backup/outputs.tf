output "vault_name" {
  description = "Name of the Recovery Services vault"
  value       = azurerm_recovery_services_vault.this.name
}

output "vault_id" {
  description = "ID of the Recovery Services vault"
  value       = azurerm_recovery_services_vault.this.id
}

output "policies" {
  description = "By policy name: resource group, vault name and policy ID (the `backup_policies` var of `azure/vms`)"
  value = {
    for k, p in azurerm_backup_policy_vm.this : k => {
      resource_group_name = var.resource_group_name
      vault_name          = azurerm_recovery_services_vault.this.name
      policy_id           = p.id
    }
  }
}
