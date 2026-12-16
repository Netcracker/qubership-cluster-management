# azure/acr

Creates the Azure Container Registry of a stack with the admin user off, gives the kubelet identity of the AKS
cluster the AcrPull role, and makes further role assignments from a list.

## Notes

- Optional: Nexus and the offline bundle do not use it. `stacks/catalog/azure/acr.yaml` reads the kubelet identity
  from the `azure/kubernetes` state, so apply it after the cluster.
- Without `name` the registry name is the environment without its non-alphanumeric characters plus `acr`; registry
  names are unique in Azure, so a clash needs an explicit `name`.
- A registry without public network access needs the Premium SKU and a private endpoint, which this component does
  not create.

<!-- BEGIN_TF_DOCS -->
## Component dependencies

| Instance | Declared in | Needs component (output) | Catalog file |
| --- | --- | --- | --- |
| `acr` | `vars.resource_group_name` | `network` (`.resource_group_name`) | `stacks/catalog/azure/acr.yaml` |
| `acr` | `vars.kubelet_identity_object_id` | `kubernetes` (`.kubelet_identity_object_id`) | `stacks/catalog/azure/acr.yaml` |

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
| [azurerm_container_registry.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/container_registry) | resource |
| [azurerm_role_assignment.extra](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.kubelet_pull](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [terraform_data.run](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment name; the names of the created resources start with it | `string` | n/a | yes |
| <a name="input_region"></a> [region](#input\_region) | Azure region of the resources | `string` | n/a | yes |
| <a name="input_resource_group_name"></a> [resource\_group\_name](#input\_resource\_group\_name) | Resource group of the registry | `string` | n/a | yes |
| <a name="input_cloud"></a> [cloud](#input\_cloud) | Cloud identifier, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_cost_tags"></a> [cost\_tags](#input\_cost\_tags) | Extra cost-allocation tags, for example `{ cost-center = "cc-1234", owner = "team-x" }`; the mandatory tags (`tenant`, `stage`, `environment`, `cloud`, `managed-by`) win over keys of the same name | `map(string)` | `{}` | no |
| <a name="input_kubelet_identity_object_id"></a> [kubelet\_identity\_object\_id](#input\_kubelet\_identity\_object\_id) | Kubelet identity of the AKS cluster (`azure/kubernetes` output), which gets AcrPull; null for none | `string` | `null` | no |
| <a name="input_name"></a> [name](#input\_name) | Registry name (5-50 letters and digits, unique in Azure); null derives it from `environment` | `string` | `null` | no |
| <a name="input_public_network_access_enabled"></a> [public\_network\_access\_enabled](#input\_public\_network\_access\_enabled) | Reach the registry from public networks; a private registry needs the Premium SKU and a private endpoint | `bool` | `true` | no |
| <a name="input_role_assignments"></a> [role\_assignments](#input\_role\_assignments) | Further role assignments on the registry, for example AcrPush for a CI identity | <pre>list(object({<br/>    principal_id         = string<br/>    role_definition_name = string<br/>  }))</pre> | `[]` | no |
| <a name="input_run_tags"></a> [run\_tags](#input\_run\_tags) | Tags of a temporary environment, all four or none: `qcm-run-id`, `qcm-owner`, `qcm-flow` (`nightly` or `dev`) and `qcm-expires-at` (UTC epoch seconds). Passed as `TF_VAR_run_tags`, never set in a stack file; other values are refused until the environment is destroyed | `map(string)` | `{}` | no |
| <a name="input_sku"></a> [sku](#input\_sku) | Registry SKU: `Basic`, `Standard` or `Premium` (private endpoints and geo-replication need Premium) | `string` | `"Standard"` | no |
| <a name="input_stage"></a> [stage](#input\_stage) | Stage name, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_tenant"></a> [tenant](#input\_tenant) | Customer identifier, passed by Atmos from the stack context | `string` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_login_server"></a> [login\_server](#output\_login\_server) | Login server of the registry, the prefix of its image names |
| <a name="output_registry_id"></a> [registry\_id](#output\_registry\_id) | Azure resource ID of the registry |
<!-- END_TF_DOCS -->
