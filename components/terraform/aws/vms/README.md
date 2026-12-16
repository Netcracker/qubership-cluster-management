# aws/vms

Creates a group of EC2 VMs (cluster nodes, the jump host or a service VM) with a key pair and a security group. Traffic is unrestricted inside the group; the listed ports are open from the allowed CIDR blocks.

## Notes

- Each group is its own Atmos component and state; the Kubemarine stacks inherit one abstract VM component.

## Data disks

`data_disks` (a group default) and `vms.<vm>.data_disks` (a per-VM override; `{}` means no disks) create one encrypted EBS volume per entry and attach it to the VM. Each disk has an explicit `slot` (0 to 10) that fixes the device name `/dev/sdf` to `/dev/sdp`; keep it stable.
Volumes are separate resources: adding or removing one never touches the VM.
The type is gp3 unless set; `iops` is allowed for gp3, io1 and io2, `throughput` for gp3 only, `caching` is not supported.
`kms_key_arn` encrypts the data volumes with your key (null uses the AWS managed key); the root disk is not affected.
Data volumes carry no `backup-plan` tag: the backup of the tagged VM already includes its attached volumes.

The output `disks` lists the disks of each VM by slot with the `device` path to use inside the guest. Nitro instances show EBS volumes as NVMe devices, so find a volume by `/dev/disk/by-id/nvme-Amazon_Elastic_Block_Store_vol...` (the volume ID without the dash), not by the `/dev/sd` name.

## Instance identity

If you set an instance profile (`iam_instance_profile`), pods can use its permissions through IMDS. Set `metadata_hop_limit` to 1 if pods do not need IMDS. With the default 2, any workload on the node can reach the profile; with 1, pods without host networking cannot. Grant the profile only what every pod may have.

`user_data` is not for secrets: the value is stored in the state, shown in plans and readable from IMDS by every process on the VM.

## Changing settings of existing VMs

The new inputs keep today's behaviour by default (`data_disks` is `{}`, `metadata_hop_limit` is 2, the others are null), so an existing stack plans no change. Setting them later has these effects:

| Setting | Effect |
| --- | --- |
| `vms.<vm>.private_ip` | Replaces the instance |
| `user_data` | Stops and starts the instance in place (`user_data_replace_on_change` stays off) |
| `root_volume_type`, `root_iops`, `root_throughput` | Modifies the root volume in place |
| `iam_instance_profile` | Changes the instance in place |
| `metadata_hop_limit` | Changes the instance metadata options in place |
| Adding or removing a data disk | Own resources; the VM is not touched |
| Changing the `slot` of a data disk | Replaces the attachment (detach and attach), not the volume |
| Changing `kms_key_arn` with existing data disks | Replaces the volumes: data loss |
| Shrinking `size_gb` of a data disk | AWS cannot shrink a volume: the apply fails or the volume is replaced (data loss); do not shrink |
| Changing the `type` of a data disk | Modifies the volume in place (some changes are limited by AWS to once in six hours) |

<!-- BEGIN_TF_DOCS -->
## Component dependencies

| Instance | Declared in | Needs component (output) | Catalog file |
| --- | --- | --- | --- |
| `jump-host` | `vars.vpc_id` | `network` (`.vpc_id`) | `stacks/catalog/kubemarine/aws-vms.yaml` |
| `jump-host` | `vars.subnet_ids` | `network` (`.subnet_ids`) | `stacks/catalog/kubemarine/aws-vms.yaml` |
| `nexus` | `vars.vpc_id` | `network` (`.vpc_id`) | `stacks/catalog/kubemarine/aws-vms.yaml` |
| `nexus` | `vars.subnet_ids` | `network` (`.subnet_ids`) | `stacks/catalog/kubemarine/aws-vms.yaml` |
| `nexus` | `vars.allowed_cidrs` | `network` (`.vpc_cidr`) | `stacks/catalog/kubemarine/aws-vms.yaml` |
| `vms` | `vars.vpc_id` | `network` (`.vpc_id`) | `stacks/catalog/kubemarine/aws-vms.yaml` |
| `vms` | `vars.subnet_ids` | `network` (`.subnet_ids`) | `stacks/catalog/kubemarine/aws-vms.yaml` |
| `vms` | `vars.allowed_cidrs` | `network` (`.vpc_cidr`) | `stacks/catalog/kubemarine/aws-vms.yaml` |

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
| [aws_ebs_volume.data](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ebs_volume) | resource |
| [aws_instance.vm](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/instance) | resource |
| [aws_key_pair.main](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/key_pair) | resource |
| [aws_security_group.main](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_volume_attachment.data](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/volume_attachment) | resource |
| [aws_vpc_security_group_egress_rule.outbound](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_egress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.internal](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.ports](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [terraform_data.run](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_allowed_cidrs"></a> [allowed\_cidrs](#input\_allowed\_cidrs) | Sources for ports: the VPC CIDR for private groups, operator CIDRs for the jump host | `list(string)` | n/a | yes |
| <a name="input_ami_id"></a> [ami\_id](#input\_ami\_id) | ID of the machine image of the VMs | `string` | n/a | yes |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment name; the names of the created resources start with it | `string` | n/a | yes |
| <a name="input_name"></a> [name](#input\_name) | Group name: resource name prefix and the first Role tag | `string` | n/a | yes |
| <a name="input_ssh_public_key"></a> [ssh\_public\_key](#input\_ssh\_public\_key) | Public half of the SOPS-stored key (TF\_VAR\_ssh\_public\_key from sops exec-env) | `string` | n/a | yes |
| <a name="input_subnet_ids"></a> [subnet\_ids](#input\_subnet\_ids) | IDs of the subnets, by subnet key | `map(string)` | n/a | yes |
| <a name="input_vms"></a> [vms](#input\_vms) | VMs by name; roles are Kubemarine roles (balancer, control-plane, worker) or empty | <pre>map(object({<br/>    roles         = optional(list(string), [])<br/>    instance_type = string<br/>    subnet        = string<br/>    volume_size   = optional(number, 50)<br/>    private_ip    = optional(string)<br/>    data_disks = optional(map(object({<br/>      size_gb    = number<br/>      slot       = number<br/>      type       = optional(string)<br/>      iops       = optional(number)<br/>      throughput = optional(number)<br/>      caching    = optional(string)<br/>      mount_path = optional(string)<br/>    })))<br/>  }))</pre> | n/a | yes |
| <a name="input_vpc_id"></a> [vpc\_id](#input\_vpc\_id) | ID of the VPC of the VMs | `string` | n/a | yes |
| <a name="input_backup_plan"></a> [backup\_plan](#input\_backup\_plan) | Name of the AWS Backup plan of `aws/backup` that takes the VMs (the tag `backup-plan`), or null for no backup | `string` | `null` | no |
| <a name="input_cloud"></a> [cloud](#input\_cloud) | Cloud identifier, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_cost_tags"></a> [cost\_tags](#input\_cost\_tags) | Extra cost-allocation tags, for example `{ cost-center = "cc-1234", owner = "team-x" }`; the mandatory tags (`tenant`, `stage`, `environment`, `cloud`, `managed-by`) win over keys of the same name | `map(string)` | `{}` | no |
| <a name="input_data_disks"></a> [data\_disks](#input\_data\_disks) | Data disks of every VM of the group by name (the device key); a VM overrides the whole map with `vms.<vm>.data_disks`, `{}` means no disks; `slot` (0 to 10) fixes the device name `/dev/sdf` to `/dev/sdp` | <pre>map(object({<br/>    size_gb    = number<br/>    slot       = number<br/>    type       = optional(string)<br/>    iops       = optional(number)<br/>    throughput = optional(number)<br/>    caching    = optional(string)<br/>    mount_path = optional(string)<br/>  }))</pre> | `{}` | no |
| <a name="input_iam_instance_profile"></a> [iam\_instance\_profile](#input\_iam\_instance\_profile) | Name of the IAM instance profile of the VMs, null for none | `string` | `null` | no |
| <a name="input_kms_key_arn"></a> [kms\_key\_arn](#input\_kms\_key\_arn) | ARN of the KMS key of the data disks, null for the AWS managed key; the root disk is not affected, and changing it replaces the data volumes (data loss) | `string` | `null` | no |
| <a name="input_local_endpoint"></a> [local\_endpoint](#input\_local\_endpoint) | Floci endpoint of the local lab; null uses the real cloud APIs and the normal credential chain | `string` | `null` | no |
| <a name="input_metadata_hop_limit"></a> [metadata\_hop\_limit](#input\_metadata\_hop\_limit) | Hop limit of the instance metadata (IMDS) responses; 2 lets pods without host networking reach IMDS, set 1 when no pod needs IMDS: pods then cannot use the instance profile | `number` | `2` | no |
| <a name="input_ports"></a> [ports](#input\_ports) | TCP ports open to `allowed_cidrs` | `list(number)` | <pre>[<br/>  22<br/>]</pre> | no |
| <a name="input_public"></a> [public](#input\_public) | Give the VMs public IPs; the subnet must route to the Internet | `bool` | `false` | no |
| <a name="input_region"></a> [region](#input\_region) | AWS region of the resources | `string` | `"us-east-1"` | no |
| <a name="input_root_iops"></a> [root\_iops](#input\_root\_iops) | IOPS of the root disks (gp3, io1, io2), null keeps the default; needs `root_volume_type` | `number` | `null` | no |
| <a name="input_root_throughput"></a> [root\_throughput](#input\_root\_throughput) | Throughput of the root disks in MiB/s (gp3 only), null keeps the default; needs `root_volume_type` | `number` | `null` | no |
| <a name="input_root_volume_type"></a> [root\_volume\_type](#input\_root\_volume\_type) | Volume type of the root disks, null keeps the type of the machine image | `string` | `null` | no |
| <a name="input_run_tags"></a> [run\_tags](#input\_run\_tags) | Tags of a temporary environment, all four or none: `qcm-run-id`, `qcm-owner`, `qcm-flow` (`nightly` or `dev`) and `qcm-expires-at` (UTC epoch seconds). Passed as `TF_VAR_run_tags`, never set in a stack file; other values are refused until the environment is destroyed | `map(string)` | `{}` | no |
| <a name="input_security_group_ids"></a> [security\_group\_ids](#input\_security\_group\_ids) | IDs of existing security groups of the VMs; null creates its own security group and rules, a list uses exactly these groups and creates no security group and no rule. Set at installation. Setting it on an applied stack that created the security group plans its deletion; run `task test:upgrade-plan STRICT=true` first. | `list(string)` | `null` | no |
| <a name="input_stage"></a> [stage](#input\_stage) | Stage name, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_tenant"></a> [tenant](#input\_tenant) | Customer identifier, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_user_data"></a> [user\_data](#input\_user\_data) | User data of the VMs (plain text), null for none; a change stops and starts the VMs in place. Not for secrets: the value is stored in the state, shown in plans and readable from IMDS by every process on the VM | `string` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_disks"></a> [disks](#output\_disks) | Data disks by VM name, sorted by slot: key, slot, mount path and the device path in the guest |
| <a name="output_vms"></a> [vms](#output\_vms) | The created VMs: name, roles, address (public or private, by `public`) and internal address |
<!-- END_TF_DOCS -->
