# gcp/vms

Creates a group of Compute Engine VMs with firewall rules: traffic is unrestricted inside the group, and the listed ports are open from the allowed CIDR blocks.

## Notes

- Each group is its own Atmos component and state; the Kubemarine stacks inherit one abstract VM component.

## Data disks

- `data_disks` (group) and `vms.<vm>.data_disks` (per VM; null inherits the group, `{}` means none) create one persistent disk per key. The disk is named `<environment>-<vm>-<disk>`, lives in the VM zone, and is attached inline to the instance, so adding a disk does not touch the VM. The guest sees it as `/dev/disk/by-id/google-<key>`; the `disks` output lists it per VM.
- Types are `pd-standard`, `pd-balanced` (default) and `pd-ssd`; `iops`, `throughput` and `caching` are not supported.
- `kms_key_self_link` encrypts the data disks only; the boot disks keep the Google-managed key.
- Data disks add cost: each one is billed for its full size.
- Known gap: this repository has no backup component for Google Cloud VMs, so the disks are not backed up.

## Service account

With the default scope `cloud-platform`, the scope hands the access limit to IAM: the roles of the service account are the only limit. Every pod on the VM can get a token of the service account from the metadata server, so keep its roles minimal.

Once a service account is set, `allow_stopping_for_update` is on, so a later `instance_type` change stops the VMs without a failing plan. Removing the service account turns the flag off in the same apply that needs the stop, so that apply fails. To remove the service account, stop the VMs first (for example with `gcloud compute instances stop`), then apply the removal and let the apply start them again.

## Changes that replace or stop a VM or a disk

| Setting | Effect |
| --- | --- |
| `vms.<vm>.private_ip` set on an existing VM | replaces the VM (`network_ip` is ForceNew) |
| `boot_disk_type` | replaces the VM (`initialize_params` is ForceNew) |
| `service_account` | in-place; the VM is stopped for the change (`allow_stopping_for_update`) |
| Data disk added or removed | own resource; the VM is not replaced |
| Data disk `type` change or shrinking `size_gb` | replaces the disk: data loss |
| `kms_key_self_link` change | replaces the data disks: data loss |

<!-- BEGIN_TF_DOCS -->
## Component dependencies

| Instance | Declared in | Needs component (output) | Catalog file |
| --- | --- | --- | --- |
| `jump-host` | `vars.vpc_id` | `network` (`.vpc_id`) | `stacks/catalog/kubemarine/gcp-vms.yaml` |
| `jump-host` | `vars.subnet_ids` | `network` (`.subnet_ids`) | `stacks/catalog/kubemarine/gcp-vms.yaml` |
| `nexus` | `vars.vpc_id` | `network` (`.vpc_id`) | `stacks/catalog/kubemarine/gcp-vms.yaml` |
| `nexus` | `vars.subnet_ids` | `network` (`.subnet_ids`) | `stacks/catalog/kubemarine/gcp-vms.yaml` |
| `nexus` | `vars.allowed_cidrs` | `network` (`.vpc_cidr`) | `stacks/catalog/kubemarine/gcp-vms.yaml` |
| `vms` | `vars.vpc_id` | `network` (`.vpc_id`) | `stacks/catalog/kubemarine/gcp-vms.yaml` |
| `vms` | `vars.subnet_ids` | `network` (`.subnet_ids`) | `stacks/catalog/kubemarine/gcp-vms.yaml` |
| `vms` | `vars.allowed_cidrs` | `network` (`.vpc_cidr`) | `stacks/catalog/kubemarine/gcp-vms.yaml` |

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.8.0, < 2.0.0 |
| <a name="requirement_google"></a> [google](#requirement\_google) | ~> 7.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [google_compute_address.internal](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_address) | resource |
| [google_compute_disk.data](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_disk) | resource |
| [google_compute_firewall.internal](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_firewall) | resource |
| [google_compute_firewall.ports](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_firewall) | resource |
| [google_compute_instance.vm](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_instance) | resource |
| [terraform_data.run](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_allowed_cidrs"></a> [allowed\_cidrs](#input\_allowed\_cidrs) | Sources for ports: the subnet CIDR for private groups, operator CIDRs for the jump host | `list(string)` | n/a | yes |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment name; the names of the created resources start with it | `string` | n/a | yes |
| <a name="input_location"></a> [location](#input\_location) | Zone for the VMs | `string` | n/a | yes |
| <a name="input_name"></a> [name](#input\_name) | Group name: resource name prefix and network tag | `string` | n/a | yes |
| <a name="input_project_id"></a> [project\_id](#input\_project\_id) | Google Cloud project of the VMs | `string` | n/a | yes |
| <a name="input_region"></a> [region](#input\_region) | Google Cloud region of the resources | `string` | n/a | yes |
| <a name="input_ssh_public_key"></a> [ssh\_public\_key](#input\_ssh\_public\_key) | Public half of the SOPS-stored key (TF\_VAR\_ssh\_public\_key from sops exec-env) | `string` | n/a | yes |
| <a name="input_subnet_ids"></a> [subnet\_ids](#input\_subnet\_ids) | IDs of the subnets, by subnet key | `map(string)` | n/a | yes |
| <a name="input_vms"></a> [vms](#input\_vms) | VMs by name; roles are Kubemarine roles or empty; `instance_type` is the machine type; `data_disks` overrides the group `data_disks` (null inherits, `{}` means none); `private_ip` reserves a fixed internal address | <pre>map(object({<br/>    roles         = optional(list(string), [])<br/>    instance_type = string<br/>    subnet        = string<br/>    volume_size   = optional(number, 50)<br/>    private_ip    = optional(string)<br/>    data_disks = optional(map(object({<br/>      size_gb    = number<br/>      slot       = number<br/>      type       = optional(string)<br/>      iops       = optional(number)<br/>      throughput = optional(number)<br/>      caching    = optional(string)<br/>      mount_path = optional(string)<br/>    })))<br/>  }))</pre> | n/a | yes |
| <a name="input_vpc_id"></a> [vpc\_id](#input\_vpc\_id) | ID of the VPC network of the VMs | `string` | n/a | yes |
| <a name="input_boot_disk_type"></a> [boot\_disk\_type](#input\_boot\_disk\_type) | Type of the boot disks, for example `pd-ssd`; null keeps the provider default, and changing it replaces the VMs | `string` | `null` | no |
| <a name="input_cloud"></a> [cloud](#input\_cloud) | Cloud identifier, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_cost_tags"></a> [cost\_tags](#input\_cost\_tags) | Extra cost-allocation tags, for example `{ cost-center = "cc-1234", owner = "team-x" }`; the mandatory tags (`tenant`, `stage`, `environment`, `cloud`, `managed-by`) win over keys of the same name | `map(string)` | `{}` | no |
| <a name="input_data_disks"></a> [data\_disks](#input\_data\_disks) | Data disks of every VM, by disk key; a VM `data_disks` replaces this map (`{}` means none); `slot` (0 to 10) is stable and unique per VM, `mount_path` is used by a later guest step | <pre>map(object({<br/>    size_gb    = number<br/>    slot       = number<br/>    type       = optional(string)<br/>    iops       = optional(number)<br/>    throughput = optional(number)<br/>    caching    = optional(string)<br/>    mount_path = optional(string)<br/>  }))</pre> | `{}` | no |
| <a name="input_image"></a> [image](#input\_image) | Boot image of the VMs, as project/image or project/family | `string` | `"ubuntu-os-cloud/ubuntu-2404-lts-amd64"` | no |
| <a name="input_kms_key_self_link"></a> [kms\_key\_self\_link](#input\_kms\_key\_self\_link) | Cloud KMS key that encrypts the data disks; null keeps the Google-managed key, and the boot disks are not affected | `string` | `null` | no |
| <a name="input_ports"></a> [ports](#input\_ports) | TCP ports open to `allowed_cidrs` | `list(number)` | <pre>[<br/>  22<br/>]</pre> | no |
| <a name="input_public"></a> [public](#input\_public) | Give the VMs external IPs | `bool` | `false` | no |
| <a name="input_run_tags"></a> [run\_tags](#input\_run\_tags) | Tags of a temporary environment, all four or none: `qcm-run-id`, `qcm-owner`, `qcm-flow` (`nightly` or `dev`) and `qcm-expires-at` (UTC epoch seconds). Passed as `TF_VAR_run_tags`, never set in a stack file; other values are refused until the environment is destroyed | `map(string)` | `{}` | no |
| <a name="input_service_account"></a> [service\_account](#input\_service\_account) | Service account of the VMs with its access scopes; null attaches none | <pre>object({<br/>    email  = string<br/>    scopes = optional(list(string), ["cloud-platform"])<br/>  })</pre> | `null` | no |
| <a name="input_stage"></a> [stage](#input\_stage) | Stage name, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_tenant"></a> [tenant](#input\_tenant) | Customer identifier, passed by Atmos from the stack context | `string` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_disks"></a> [disks](#output\_disks) | Data disks by VM name, ordered by slot: key, slot, mount path and the stable device path in the guest |
| <a name="output_vms"></a> [vms](#output\_vms) | The created VMs: name, roles, address (public or private, by `public`) and internal address |
<!-- END_TF_DOCS -->
