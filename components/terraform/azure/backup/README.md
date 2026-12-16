# azure/backup

Creates the Recovery Services vault of a stack and its VM backup policies (policy type V2). A VM group of
`azure/vms` joins a policy through its `backup_policy` var (a policy name) and `backup_policies` (the `policies`
output).

## Notes

- `stacks/catalog/kubemarine/azure-vms.yaml` sets the policy `daily` for the Nexus and node groups (not the jump host,
  which holds no state), so a Kubemarine stack on Azure is backed up unless a group sets `backup_policy: null`; the
  stack imports `catalog/azure/backup`. The catalog policy
  runs at 03:00 UTC and keeps 30 daily points.
- Soft delete is on and cannot be turned off from the stack (the provider refuses it): a deleted backup item stays
  14 days in the vault, soft-deleted. The vault cannot be deleted while it holds protected or soft-deleted items, so
  `tofu destroy` of this component fails with the vault still in place.
- Destroy procedure. With the provider defaults (the `recovery_service` features all false), destroying the VM
  groups of `azure/vms` stops the protection of each VM and deletes its backup data, which leaves the items
  soft-deleted. Then either wait the 14 days, or purge them:
  1. turn soft delete off on the vault (`az backup vault backup-properties set --soft-delete-feature-state Disable`);
     a vault set to always-on soft delete cannot be purged and has to wait;
  2. undelete each item (`az backup protection undelete`) and delete it again with its data
     (`az backup protection disable --delete-backup-data true`);
  3. destroy this component.
  Until then a destroy and recreate of the stack under the same names is blocked: the old vault keeps the name.
  A VM protected again while its old item is soft-deleted gets that item back
  (`recover_soft_deleted_backup_protected_vm`, on by default).
- The local lab has no Recovery Services in its Azure emulator, so no lab stack applies this component.
- Destroy the VM groups before this component: their protected items are in the vault.

<!-- BEGIN_TF_DOCS -->
## Component dependencies

| Instance | Declared in | Needs component (output) | Catalog file |
| --- | --- | --- | --- |
| `backup` | `vars.resource_group_name` | `network` (`.resource_group_name`) | `stacks/catalog/azure/backup.yaml` |

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.8.0, < 2.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | ~> 4.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azurerm_backup_policy_vm.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/backup_policy_vm) | resource |
| [azurerm_recovery_services_vault.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/recovery_services_vault) | resource |
| [terraform_data.run](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment name; the names of the created resources start with it | `string` | n/a | yes |
| <a name="input_region"></a> [region](#input\_region) | Azure region of the resources | `string` | n/a | yes |
| <a name="input_resource_group_name"></a> [resource\_group\_name](#input\_resource\_group\_name) | Resource group of the vault | `string` | n/a | yes |
| <a name="input_cloud"></a> [cloud](#input\_cloud) | Cloud identifier, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_cost_tags"></a> [cost\_tags](#input\_cost\_tags) | Extra cost-allocation tags, for example `{ cost-center = "cc-1234", owner = "team-x" }`; the mandatory tags (`tenant`, `stage`, `environment`, `cloud`, `managed-by`) win over keys of the same name | `map(string)` | `{}` | no |
| <a name="input_policies"></a> [policies](#input\_policies) | VM backup policies (policy type V2) by name. `frequency` is `Daily` or `Weekly` (then `weekdays`); retention counts are days, weeks and months of recovery points. A VM group joins a policy through the `backup_policy` var of `azure/vms` | <pre>map(object({<br/>    frequency                      = optional(string, "Daily")<br/>    time                           = optional(string, "03:00")<br/>    weekdays                       = optional(list(string), [])<br/>    instant_restore_retention_days = optional(number, 7)<br/>    retention_daily_count          = optional(number)<br/>    retention_weekly = optional(object({<br/>      count    = number<br/>      weekdays = list(string)<br/>    }))<br/>    retention_monthly = optional(object({<br/>      count    = number<br/>      weekdays = list(string)<br/>      weeks    = list(string)<br/>    }))<br/>  }))</pre> | `{}` | no |
| <a name="input_run_tags"></a> [run\_tags](#input\_run\_tags) | Tags of a temporary environment, all four or none: `qcm-run-id`, `qcm-owner`, `qcm-flow` (`nightly` or `dev`) and `qcm-expires-at` (UTC epoch seconds). Passed as `TF_VAR_run_tags`, never set in a stack file; other values are refused until the environment is destroyed | `map(string)` | `{}` | no |
| <a name="input_stage"></a> [stage](#input\_stage) | Stage name, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_storage_mode_type"></a> [storage\_mode\_type](#input\_storage\_mode\_type) | Redundancy of the vault storage: `GeoRedundant`, `ZoneRedundant` or `LocallyRedundant` | `string` | `"GeoRedundant"` | no |
| <a name="input_tenant"></a> [tenant](#input\_tenant) | Customer identifier, passed by Atmos from the stack context | `string` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_policies"></a> [policies](#output\_policies) | By policy name: resource group, vault name and policy ID (the `backup_policies` var of `azure/vms`) |
| <a name="output_vault_id"></a> [vault\_id](#output\_vault\_id) | ID of the Recovery Services vault |
| <a name="output_vault_name"></a> [vault\_name](#output\_vault\_name) | Name of the Recovery Services vault |
<!-- END_TF_DOCS -->
