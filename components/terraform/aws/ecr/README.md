# aws/ecr

Creates the ECR repositories of a stack with a lifecycle policy each, optional pull policies, and optionally the
registry-wide scanning and replication settings.

## Notes

- Optional: `stacks/catalog/aws/ecr.yaml` lists no repository. Nexus and the offline bundle do not use ECR.
- Tags are immutable and images are scanned on push unless a repository says otherwise. The lifecycle policy expires
  untagged images after `expire_untagged_after_days` and keeps the last `keep_last_images` images.
- `scan_type` and `replication_regions` change settings of the whole registry of the account and region, not only
  of these repositories.
- A repository with images is deleted only with `force_delete: true`.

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
| [aws_ecr_lifecycle_policy.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ecr_lifecycle_policy) | resource |
| [aws_ecr_registry_scanning_configuration.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ecr_registry_scanning_configuration) | resource |
| [aws_ecr_replication_configuration.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ecr_replication_configuration) | resource |
| [aws_ecr_repository.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ecr_repository) | resource |
| [aws_ecr_repository_policy.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ecr_repository_policy) | resource |
| [terraform_data.run](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment name; the names of the created resources start with it | `string` | n/a | yes |
| <a name="input_cloud"></a> [cloud](#input\_cloud) | Cloud identifier, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_cost_tags"></a> [cost\_tags](#input\_cost\_tags) | Extra cost-allocation tags, for example `{ cost-center = "cc-1234", owner = "team-x" }`; the mandatory tags (`tenant`, `stage`, `environment`, `cloud`, `managed-by`) win over keys of the same name | `map(string)` | `{}` | no |
| <a name="input_kms_key_arn"></a> [kms\_key\_arn](#input\_kms\_key\_arn) | KMS key that encrypts the repositories; null uses the AWS managed key of ECR | `string` | `null` | no |
| <a name="input_local_endpoint"></a> [local\_endpoint](#input\_local\_endpoint) | Floci endpoint of the local lab; null uses the real cloud APIs and the normal credential chain | `string` | `null` | no |
| <a name="input_region"></a> [region](#input\_region) | AWS region of the resources | `string` | `"us-east-1"` | no |
| <a name="input_replication_regions"></a> [replication\_regions](#input\_replication\_regions) | Regions the registry replicates every repository to; empty for none | `list(string)` | `[]` | no |
| <a name="input_repositories"></a> [repositories](#input\_repositories) | ECR repositories by name. Tags are immutable and images scanned on push by default; the lifecycle policy keeps the last `keep_last_images` tagged images and expires untagged ones after `expire_untagged_after_days`. `pull_principals` are IAM ARNs allowed to pull | <pre>map(object({<br/>    image_tag_mutability       = optional(string, "IMMUTABLE")<br/>    scan_on_push               = optional(bool, true)<br/>    force_delete               = optional(bool, false)<br/>    keep_last_images           = optional(number, 30)<br/>    expire_untagged_after_days = optional(number, 7)<br/>    pull_principals            = optional(list(string), [])<br/>  }))</pre> | `{}` | no |
| <a name="input_run_tags"></a> [run\_tags](#input\_run\_tags) | Tags of a temporary environment, all four or none: `qcm-run-id`, `qcm-owner`, `qcm-flow` (`nightly` or `dev`) and `qcm-expires-at` (UTC epoch seconds). Passed as `TF_VAR_run_tags`, never set in a stack file; other values are refused until the environment is destroyed | `map(string)` | `{}` | no |
| <a name="input_scan_type"></a> [scan\_type](#input\_scan\_type) | Registry scanning: `BASIC` (on push) or `ENHANCED` (continuous, Amazon Inspector); null leaves the registry setting as it is | `string` | `null` | no |
| <a name="input_stage"></a> [stage](#input\_stage) | Stage name, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_tenant"></a> [tenant](#input\_tenant) | Customer identifier, passed by Atmos from the stack context | `string` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_repository_arns"></a> [repository\_arns](#output\_repository\_arns) | Repository ARNs by repository name |
| <a name="output_repository_urls"></a> [repository\_urls](#output\_repository\_urls) | Repository URLs by repository name, for example the image prefix of a Helm value |
<!-- END_TF_DOCS -->
