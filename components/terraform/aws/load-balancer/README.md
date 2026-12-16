# aws/load-balancer

Creates the Application Load Balancer that publishes the web consoles of a stack (Argo CD, Kiali, the MinIO console and Headlamp): HTTP and HTTPS listeners, host rules and target groups that forward to the node ports of their services.

## Notes

- It reads the cluster node and the Kubernetes services, so it is applied after the applications.
- `data.aws_instance.node` needs exactly one running instance in the VPC: the node of the local lab.
- The host rules are fixed: `argocd.localhost`, `kiali.localhost`, `minio.localhost` and `headlamp.localhost`.

<!-- BEGIN_TF_DOCS -->
## Component dependencies

| Instance | Declared in | Needs component (output) | Catalog file |
| --- | --- | --- | --- |
| every instance | `vars.kubeconfig_path` | the Kubernetes cluster of the stack (component `kubernetes` or `kubemarine`) | — |
| `load-balancer` | `vars.vpc_id` | `network` (`.vpc_id`) | `stacks/catalog/aws/load-balancer.yaml` |
| `load-balancer` | `vars.subnet_ids` | `network` (`.subnet_ids`) | `stacks/catalog/aws/load-balancer.yaml` |

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.8.0, < 2.0.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.0 |
| <a name="requirement_kubernetes"></a> [kubernetes](#requirement\_kubernetes) | ~> 3.3 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_lb.argocd](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb) | resource |
| [aws_lb_listener.http](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb_listener) | resource |
| [aws_lb_listener.https](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb_listener) | resource |
| [aws_lb_target_group.entry](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb_target_group) | resource |
| [aws_lb_target_group_attachment.entry](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb_target_group_attachment) | resource |
| [aws_security_group.alb](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_vpc_security_group_egress_rule.entry](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_egress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.http](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.https](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [terraform_data.run](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [aws_instance.node](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/instance) | data source |
| [aws_vpc.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/vpc) | data source |
| [kubernetes_service_v1.entry](https://registry.terraform.io/providers/hashicorp/kubernetes/latest/docs/data-sources/service_v1) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment name; the names of the created resources start with it | `string` | n/a | yes |
| <a name="input_stage"></a> [stage](#input\_stage) | Stage name, passed by Atmos from the stack context | `string` | n/a | yes |
| <a name="input_subnet_ids"></a> [subnet\_ids](#input\_subnet\_ids) | IDs of the subnets, by subnet key | `map(string)` | n/a | yes |
| <a name="input_vpc_id"></a> [vpc\_id](#input\_vpc\_id) | ID of the VPC of the load balancer and its target groups | `string` | n/a | yes |
| <a name="input_certificate_arn"></a> [certificate\_arn](#input\_certificate\_arn) | ARN of the ACM certificate for the HTTPS listener. Set: HTTPS on port 443 (TLS 1.3/1.2 policy) and HTTP redirects to it. Null: plain HTTP only | `string` | `null` | no |
| <a name="input_cloud"></a> [cloud](#input\_cloud) | Cloud identifier, passed by Atmos from the stack context | `string` | `null` | no |
| <a name="input_cost_tags"></a> [cost\_tags](#input\_cost\_tags) | Extra cost-allocation tags, for example `{ cost-center = "cc-1234", owner = "team-x" }`; the mandatory tags (`tenant`, `stage`, `environment`, `cloud`, `managed-by`) win over keys of the same name | `map(string)` | `{}` | no |
| <a name="input_entry_service"></a> [entry\_service](#input\_entry\_service) | Service of the entry Gateway that the ALB forwards to, and the path of its health check | <pre>object({<br/>    name              = optional(string, "entry")<br/>    namespace         = optional(string, "ingress")<br/>    health_check_path = optional(string, "/healthz")<br/>  })</pre> | `{}` | no |
| <a name="input_ingress_cidrs"></a> [ingress\_cidrs](#input\_ingress\_cidrs) | IPv4 CIDR blocks allowed to reach the load balancer on ports 80 and 443; one security group rule per block and port. The default allows every address; narrow it together with internal = true for a private ALB | `list(string)` | <pre>[<br/>  "0.0.0.0/0"<br/>]</pre> | no |
| <a name="input_internal"></a> [internal](#input\_internal) | Create an internal (private) load balancer, reachable from inside the VPC and connected networks only. Default false: internet-facing | `bool` | `false` | no |
| <a name="input_kubeconfig_path"></a> [kubeconfig\_path](#input\_kubeconfig\_path) | Kubeconfig for this deployment; null preserves the environment-based path | `string` | `null` | no |
| <a name="input_local_endpoint"></a> [local\_endpoint](#input\_local\_endpoint) | Floci endpoint of the local lab; null uses the real cloud APIs and the normal credential chain | `string` | `null` | no |
| <a name="input_region"></a> [region](#input\_region) | AWS region of the resources | `string` | `"us-east-1"` | no |
| <a name="input_run_tags"></a> [run\_tags](#input\_run\_tags) | Tags of a temporary environment, all four or none: `qcm-run-id`, `qcm-owner`, `qcm-flow` (`nightly` or `dev`) and `qcm-expires-at` (UTC epoch seconds). Passed as `TF_VAR_run_tags`, never set in a stack file; other values are refused until the environment is destroyed | `map(string)` | `{}` | no |
| <a name="input_tenant"></a> [tenant](#input\_tenant) | Customer identifier, passed by Atmos from the stack context | `string` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_entry_node_port"></a> [entry\_node\_port](#output\_entry\_node\_port) | Node port of the entry Gateway that the ALB forwards to |
<!-- END_TF_DOCS -->
