# aws/codeartifact

Creates the CodeArtifact domain of a stack, encrypted with its own KMS key, its repositories with upstreams and
public external connections, and optionally a domain policy that lets listed principals read every repository.

## Notes

- Optional: `stacks/catalog/aws/codeartifact.yaml` lists no repository. Nexus and the offline bundle do not use
  CodeArtifact.
- The usual layout is one repository per public source (`external_connection`, for example `public:npmjs`) and a
  repository that names it as its upstream. Upstreams are one level deep: an upstream has no upstreams itself.
- The domain is named after the environment. The KMS key rotates every year; a deleted key is kept for
  `kms_deletion_window_days` (30 by default).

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
| [aws_codeartifact_domain.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/codeartifact_domain) | resource |
| [aws_codeartifact_domain_permissions_policy.read](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/codeartifact_domain_permissions_policy) | resource |
| [aws_codeartifact_repository.base](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/codeartifact_repository) | resource |
| [aws_codeartifact_repository.chained](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/codeartifact_repository) | resource |
| [aws_kms_alias.domain](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_alias) | resource |
| [aws_kms_key.domain](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_key) | resource |
| [terraform_data.run](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment name; the names of the created resources start with it | `string` | n/a | yes |
| <a name="input_cloud"></a> [cloud](#input\_cloud) | Cloud identifier, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_cost_tags"></a> [cost\_tags](#input\_cost\_tags) | Extra cost-allocation tags, for example `{ cost-center = "cc-1234", owner = "team-x" }`; the mandatory tags (`tenant`, `stage`, `environment`, `cloud`, `managed-by`) win over keys of the same name | `map(string)` | `{}` | no |
| <a name="input_kms_deletion_window_days"></a> [kms\_deletion\_window\_days](#input\_kms\_deletion\_window\_days) | Days before a deleted KMS key of the domain is removed (7 to 30) | `number` | `30` | no |
| <a name="input_local_endpoint"></a> [local\_endpoint](#input\_local\_endpoint) | Floci endpoint of the local lab; null uses the real cloud APIs and the normal credential chain | `string` | `null` | no |
| <a name="input_read_principals"></a> [read\_principals](#input\_read\_principals) | IAM ARNs allowed to read every repository of the domain (get a token, read packages) | `list(string)` | `[]` | no |
| <a name="input_region"></a> [region](#input\_region) | AWS region of the resources | `string` | `"us-east-1"` | no |
| <a name="input_repositories"></a> [repositories](#input\_repositories) | Repositories of the domain by name. `upstreams` are other repositories of this domain, searched in order; `external_connection` is a public source such as `public:npmjs`, `public:pypi` or `public:maven-central` | <pre>map(object({<br/>    description         = optional(string)<br/>    upstreams           = optional(list(string), [])<br/>    external_connection = optional(string)<br/>  }))</pre> | `{}` | no |
| <a name="input_run_tags"></a> [run\_tags](#input\_run\_tags) | Tags of a temporary environment, all four or none: `qcm-run-id`, `qcm-owner`, `qcm-flow` (`nightly` or `dev`) and `qcm-expires-at` (UTC epoch seconds). Passed as `TF_VAR_run_tags`, never set in a stack file; other values are refused until the environment is destroyed | `map(string)` | `{}` | no |
| <a name="input_stage"></a> [stage](#input\_stage) | Stage name, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_tenant"></a> [tenant](#input\_tenant) | Customer identifier, passed by Atmos from the stack context | `string` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_domain"></a> [domain](#output\_domain) | Name of the CodeArtifact domain |
| <a name="output_domain_owner"></a> [domain\_owner](#output\_domain\_owner) | Account that owns the domain, needed by `aws codeartifact login` |
| <a name="output_repository_arns"></a> [repository\_arns](#output\_repository\_arns) | Repository ARNs by repository name |
<!-- END_TF_DOCS -->
