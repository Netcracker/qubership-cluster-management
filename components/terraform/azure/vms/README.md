# azure/vms

Creates a group of Linux VMs with network interfaces, a network security group and optional public IP addresses. Traffic is unrestricted inside the group; the listed ports are open from the allowed CIDR blocks.

## Notes

- Each group is its own Atmos component and state; the Kubemarine stacks inherit one abstract VM component.

## Data disks

- `data_disks` (group) and `vms.<vm>.data_disks` (per VM; null inherits the group, `{}` means none) create one managed disk per entry and attach it with `lun = slot`. Resource keys are `<vm>/<disk>`; the disk is named `<environment>-<vm>-<disk>`.
- `slot` is explicit and stable (0 to 10, unique per VM). The guest device is `/dev/disk/azure/scsi1/lun<slot>`; the `disks` output lists it with `mount_path` for a later guest step.
- `type` is `Standard_LRS`, `StandardSSD_LRS` (default) or `Premium_LRS`. `iops` and `throughput` are rejected: Ultra and Premium SSD v2 disks need a zone and `ultra_ssd_enabled`, which this component does not offer.
- `disk_encryption_set_id` applies to data disks only; the OS disk is not affected.
- Backup: the VM backup of `backup_policy` includes every attached data disk; the disks need no policy of their own.
- Data disks add cost; size them for the role of the VM.
- Host caching of a data disk defaults to `None`; set `caching` to `ReadOnly` or `ReadWrite` for read-heavy disks.

## Managed identity

If you set `identity`, every pod on the VM can request a managed identity token from IMDS. Assign only roles that every pod may have.

## Settings that replace or stop a VM

Every new input defaults to what the VMs have today, so an existing stack plans no change. Setting one on an existing VM has this effect:

| Setting | Effect |
| --- | --- |
| `encryption_at_host` | In place, with deallocate: the VM stops during the change; the subscription feature `EncryptionAtHost` must be registered first |
| `os_disk_type` | In place, with deallocate: the VM stops during the change |
| `private_ip` (NIC Dynamic to Static) | In place |
| `identity` | In place |
| `boot_diagnostics` | In place |
| Data disks | Own resources; they never touch the VM |
| A changed `slot` (LUN) | Replaces the attachment (detach and attach), not the disk |
| Shrinking `size_gb` | Not allowed by Azure: the plan replaces the disk and its data is lost |
| A changed `disk_encryption_set_id` | Re-encrypts or replaces the disks; check the plan before applying, the data of a replaced disk is lost |

<!-- BEGIN_TF_DOCS -->
## Component dependencies

| Instance | Declared in | Needs component (output) | Catalog file |
| --- | --- | --- | --- |
| `jump-host` | `vars.resource_group_name` | `network` (`.resource_group_name`) | `stacks/catalog/kubemarine/azure-vms.yaml` |
| `jump-host` | `vars.subnet_ids` | `network` (`.subnet_ids`) | `stacks/catalog/kubemarine/azure-vms.yaml` |
| `jump-host` | `vars.backup_policies` | `backup` (`.policies`) | `stacks/catalog/kubemarine/azure-vms.yaml` |
| `nexus` | `vars.resource_group_name` | `network` (`.resource_group_name`) | `stacks/catalog/kubemarine/azure-vms.yaml` |
| `nexus` | `vars.subnet_ids` | `network` (`.subnet_ids`) | `stacks/catalog/kubemarine/azure-vms.yaml` |
| `nexus` | `vars.backup_policies` | `backup` (`.policies`) | `stacks/catalog/kubemarine/azure-vms.yaml` |
| `nexus` | `vars.allowed_cidrs` | `network` (`.vpc_cidr`) | `stacks/catalog/kubemarine/azure-vms.yaml` |
| `vms` | `vars.resource_group_name` | `network` (`.resource_group_name`) | `stacks/catalog/kubemarine/azure-vms.yaml` |
| `vms` | `vars.subnet_ids` | `network` (`.subnet_ids`) | `stacks/catalog/kubemarine/azure-vms.yaml` |
| `vms` | `vars.backup_policies` | `backup` (`.policies`) | `stacks/catalog/kubemarine/azure-vms.yaml` |
| `vms` | `vars.allowed_cidrs` | `network` (`.vpc_cidr`) | `stacks/catalog/kubemarine/azure-vms.yaml` |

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
| [azurerm_backup_protected_vm.vm](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/backup_protected_vm) | resource |
| [azurerm_linux_virtual_machine.vm](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/linux_virtual_machine) | resource |
| [azurerm_managed_disk.data](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/managed_disk) | resource |
| [azurerm_network_interface.vm](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/network_interface) | resource |
| [azurerm_network_interface_security_group_association.vm](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/network_interface_security_group_association) | resource |
| [azurerm_network_security_group.main](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/network_security_group) | resource |
| [azurerm_public_ip.vm](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/public_ip) | resource |
| [azurerm_virtual_machine_data_disk_attachment.data](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/virtual_machine_data_disk_attachment) | resource |
| [terraform_data.run](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_allowed_cidrs"></a> [allowed\_cidrs](#input\_allowed\_cidrs) | Sources for ports: the VNet CIDR for private groups, operator CIDRs for the jump host | `list(string)` | n/a | yes |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment name; the names of the created resources start with it | `string` | n/a | yes |
| <a name="input_name"></a> [name](#input\_name) | Group name: resource name prefix and the first Role tag | `string` | n/a | yes |
| <a name="input_region"></a> [region](#input\_region) | Azure region of the resources | `string` | n/a | yes |
| <a name="input_resource_group_name"></a> [resource\_group\_name](#input\_resource\_group\_name) | Resource group of the VMs | `string` | n/a | yes |
| <a name="input_ssh_public_key"></a> [ssh\_public\_key](#input\_ssh\_public\_key) | Public half of the SOPS-stored key (TF\_VAR\_ssh\_public\_key from sops exec-env) | `string` | n/a | yes |
| <a name="input_subnet_ids"></a> [subnet\_ids](#input\_subnet\_ids) | IDs of the subnets, by subnet key | `map(string)` | n/a | yes |
| <a name="input_vms"></a> [vms](#input\_vms) | VMs by name; roles are Kubemarine roles or empty; `instance_type` is the VM size; `private_ip` fixes the address; `data_disks` replaces the group `data_disks` (null inherits, `{}` means none) | <pre>map(object({<br/>    roles         = optional(list(string), [])<br/>    instance_type = string<br/>    subnet        = string<br/>    volume_size   = optional(number, 50)<br/>    private_ip    = optional(string)<br/>    data_disks = optional(map(object({<br/>      size_gb    = number<br/>      slot       = number<br/>      type       = optional(string)<br/>      iops       = optional(number)<br/>      throughput = optional(number)<br/>      caching    = optional(string)<br/>      mount_path = optional(string)<br/>    })))<br/>  }))</pre> | n/a | yes |
| <a name="input_backup_policies"></a> [backup\_policies](#input\_backup\_policies) | The `policies` output of `azure/backup`: resource group, vault name and policy ID per policy name | <pre>map(object({<br/>    resource_group_name = string<br/>    vault_name          = string<br/>    policy_id           = string<br/>  }))</pre> | `{}` | no |
| <a name="input_backup_policy"></a> [backup\_policy](#input\_backup\_policy) | Name of the policy in `backup_policies` that backs up every VM of the group, or null for no backup | `string` | `null` | no |
| <a name="input_boot_diagnostics"></a> [boot\_diagnostics](#input\_boot\_diagnostics) | Enable boot diagnostics with a managed storage account | `bool` | `false` | no |
| <a name="input_cloud"></a> [cloud](#input\_cloud) | Cloud identifier, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_cost_tags"></a> [cost\_tags](#input\_cost\_tags) | Extra cost-allocation tags, for example `{ cost-center = "cc-1234", owner = "team-x" }`; the mandatory tags (`tenant`, `stage`, `environment`, `cloud`, `managed-by`) win over keys of the same name | `map(string)` | `{}` | no |
| <a name="input_data_disks"></a> [data\_disks](#input\_data\_disks) | Data disks of every VM of the group by disk name; `slot` is the LUN, `type` is a managed disk type (default `StandardSSD_LRS`), `caching` defaults to `None` (Azure recommends `None` for write-heavy disks such as etcd; `ReadOnly` and `ReadWrite` are allowed), `mount_path` is used by the guest disk step | <pre>map(object({<br/>    size_gb    = number<br/>    slot       = number<br/>    type       = optional(string)<br/>    iops       = optional(number)<br/>    throughput = optional(number)<br/>    caching    = optional(string)<br/>    mount_path = optional(string)<br/>  }))</pre> | `{}` | no |
| <a name="input_disk_encryption_set_id"></a> [disk\_encryption\_set\_id](#input\_disk\_encryption\_set\_id) | ID of the disk encryption set for the data disks, or null for platform-managed keys; the OS disks are not affected | `string` | `null` | no |
| <a name="input_encryption_at_host"></a> [encryption\_at\_host](#input\_encryption\_at\_host) | Encrypt the temporary disks and caches on the VM host; needs the subscription feature `EncryptionAtHost` | `bool` | `false` | no |
| <a name="input_identity"></a> [identity](#input\_identity) | Managed identity of the VMs: `type` is `SystemAssigned`, `UserAssigned` or `SystemAssigned, UserAssigned`; null for none | <pre>object({<br/>    type         = string<br/>    identity_ids = optional(list(string), [])<br/>  })</pre> | `null` | no |
| <a name="input_image"></a> [image](#input\_image) | Marketplace image of the VMs: publisher, offer, SKU and version | `object({ publisher = string, offer = string, sku = string, version = string })` | <pre>{<br/>  "offer": "ubuntu-24_04-lts",<br/>  "publisher": "Canonical",<br/>  "sku": "server",<br/>  "version": "latest"<br/>}</pre> | no |
| <a name="input_os_disk_type"></a> [os\_disk\_type](#input\_os\_disk\_type) | Storage account type of the OS disks (`Standard_LRS`, `StandardSSD_LRS` or `Premium_LRS`), or null for `StandardSSD_LRS` | `string` | `null` | no |
| <a name="input_ports"></a> [ports](#input\_ports) | TCP ports open to `allowed_cidrs` | `list(number)` | <pre>[<br/>  22<br/>]</pre> | no |
| <a name="input_public"></a> [public](#input\_public) | Give the VMs public IPs | `bool` | `false` | no |
| <a name="input_run_tags"></a> [run\_tags](#input\_run\_tags) | Tags of a temporary environment, all four or none: `qcm-run-id`, `qcm-owner`, `qcm-flow` (`nightly` or `dev`) and `qcm-expires-at` (UTC epoch seconds). Passed as `TF_VAR_run_tags`, never set in a stack file; other values are refused until the environment is destroyed | `map(string)` | `{}` | no |
| <a name="input_stage"></a> [stage](#input\_stage) | Stage name, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_subnet_cidrs"></a> [subnet\_cidrs](#input\_subnet\_cidrs) | CIDR blocks of the subnets by subnet key, used to check `private_ip`; a subnet that is not listed is not checked | `map(string)` | `{}` | no |
| <a name="input_tenant"></a> [tenant](#input\_tenant) | Customer identifier, passed by Atmos from the stack context | `string` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_disks"></a> [disks](#output\_disks) | Data disks per VM, sorted by slot: disk name, slot, `mount_path` and the stable guest device path |
| <a name="output_vms"></a> [vms](#output\_vms) | The created VMs: name, roles, address (public or private, by `public`) and internal address |
<!-- END_TF_DOCS -->
