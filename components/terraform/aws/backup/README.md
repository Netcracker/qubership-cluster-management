# aws/backup

Creates the AWS Backup vault of a stack, encrypted with its own KMS key, the backup plans of `plans` and their
selections: a resource joins a plan through the tag `backup-plan = <plan name>` or through the ARNs a plan lists.

## Notes

- `aws/nexus` and `aws/vms` set the tag from their `backup_plan` var. It is null in the module; the product catalogs
  (`stacks/catalog/aws/nexus.yaml`, `stacks/catalog/kubemarine/aws-vms.yaml`) set `daily` (not for the jump host,
  which holds no state), so a real stack is backed up unless it sets `backup_plan: null`. The customer1 AWS lab stack
  applies this component on its Floci emulator, with `force_destroy: true` and the shortest KMS deletion window, so
  that destroy leaves nothing behind.
- The catalog plan `daily` runs at 03:00 UTC and keeps recovery points 35 days.
- `vault_lock` adds a governance-mode lock, which an IAM principal with the right permission can remove. A
  compliance lock is not offered: it cannot be removed, and the vault could never be deleted.
- With recovery points in it the vault cannot be deleted. `force_destroy: true` deletes them with the vault (the
  lab stack); real stacks keep it false and delete the recovery points on purpose first.
- The KMS key rotates every year; a deleted key is kept for `kms_deletion_window_days` (30 by default).

<!-- BEGIN_TF_DOCS -->
## Component dependencies

None declared in the stack catalog.

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.8.0, < 2.0.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_backup_plan.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/backup_plan) | resource |
| [aws_backup_selection.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/backup_selection) | resource |
| [aws_backup_vault.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/backup_vault) | resource |
| [aws_backup_vault_lock_configuration.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/backup_vault_lock_configuration) | resource |
| [aws_iam_role.backup](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy_attachment.backup](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_kms_alias.vault](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_alias) | resource |
| [aws_kms_key.vault](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_key) | resource |
| [terraform_data.run](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment name; the names of the created resources start with it | `string` | n/a | yes |
| <a name="input_cloud"></a> [cloud](#input\_cloud) | Cloud identifier, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_cost_tags"></a> [cost\_tags](#input\_cost\_tags) | Extra cost-allocation tags, for example `{ cost-center = "cc-1234", owner = "team-x" }`; the mandatory tags (`tenant`, `stage`, `environment`, `cloud`, `managed-by`) win over keys of the same name | `map(string)` | `{}` | no |
| <a name="input_force_destroy"></a> [force\_destroy](#input\_force\_destroy) | Delete the recovery points with the vault on destroy. Off for real stacks; the lab turns it on so that destroy leaves no vault behind | `bool` | `false` | no |
| <a name="input_kms_deletion_window_days"></a> [kms\_deletion\_window\_days](#input\_kms\_deletion\_window\_days) | Days before a deleted KMS key of the vault is removed (7 to 30); a destroy can be undone in that time | `number` | `30` | no |
| <a name="input_local_endpoint"></a> [local\_endpoint](#input\_local\_endpoint) | Floci endpoint of the local lab; null uses the real cloud APIs and the normal credential chain | `string` | `null` | no |
| <a name="input_plans"></a> [plans](#input\_plans) | Backup plans by name. A resource joins a plan through the tag `backup-plan = <name>` (the `backup_plan` var of `aws/nexus` and `aws/vms`) or through `resource_arns`. A rule copies to `copy_to_vault_arn` when it is set | <pre>map(object({<br/>    rules = map(object({<br/>      schedule                  = string<br/>      start_window_minutes      = optional(number, 60)<br/>      completion_window_minutes = optional(number, 180)<br/>      cold_storage_after_days   = optional(number)<br/>      delete_after_days         = number<br/>      copy_to_vault_arn         = optional(string)<br/>      copy_delete_after_days    = optional(number)<br/>    }))<br/>    resource_arns = optional(list(string), [])<br/>  }))</pre> | `{}` | no |
| <a name="input_region"></a> [region](#input\_region) | AWS region of the resources | `string` | `"us-east-1"` | no |
| <a name="input_run_tags"></a> [run\_tags](#input\_run\_tags) | Tags of a temporary environment, all four or none: `qcm-run-id`, `qcm-owner`, `qcm-flow` (`nightly` or `dev`) and `qcm-expires-at` (UTC epoch seconds). Passed as `TF_VAR_run_tags`, never set in a stack file; other values are refused until the environment is destroyed | `map(string)` | `{}` | no |
| <a name="input_stage"></a> [stage](#input\_stage) | Stage name, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_tenant"></a> [tenant](#input\_tenant) | Customer identifier, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_vault_lock"></a> [vault\_lock](#input\_vault\_lock) | Vault lock in governance mode (removable by an IAM principal with the right permission), or null for none. A compliance lock is not offered: it cannot be removed and would keep the vault forever | <pre>object({<br/>    min_retention_days = number<br/>    max_retention_days = number<br/>  })</pre> | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_kms_key_arn"></a> [kms\_key\_arn](#output\_kms\_key\_arn) | ARN of the KMS key that encrypts the vault |
| <a name="output_plan_ids"></a> [plan\_ids](#output\_plan\_ids) | IDs of the backup plans, by plan name |
| <a name="output_role_arn"></a> [role\_arn](#output\_role\_arn) | ARN of the IAM role that AWS Backup assumes |
| <a name="output_vault_arn"></a> [vault\_arn](#output\_vault\_arn) | ARN of the backup vault, for example the copy target of a plan in another region |
| <a name="output_vault_name"></a> [vault\_name](#output\_vault\_name) | Name of the backup vault |
<!-- END_TF_DOCS -->
