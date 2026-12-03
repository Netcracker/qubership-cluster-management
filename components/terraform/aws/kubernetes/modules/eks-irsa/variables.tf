variable "cluster_name" {
  description = "EKS cluster; prefix of the role names"
  type        = string
}

variable "oidc_issuer_url" {
  description = "OIDC issuer of the cluster (`aws_eks_cluster.identity`[0].oidc[0].issuer)"
  type        = string
}

variable "roles" {
  description = "Roles by short name: the service account that may assume it and the managed policies it gets"
  type = map(object({
    namespace       = string
    service_account = string
    policy_arns     = list(string)
  }))
  default = {}
}

variable "tags" {
  description = "Tags of the provider and the roles (the provider adds the cost tags)"
  type        = map(string)
  default     = {}
}

variable "existing_oidc_provider" {
  description = "Read the OIDC provider of the issuer with a data source instead of creating it (a cluster of another owner). Set at installation. Setting it on an applied stack that created the provider plans its deletion; run `task test:upgrade-plan STRICT=true` first"
  type        = bool
  default     = false
}

variable "permissions_boundary" {
  description = "ARN of an IAM policy set as the permissions boundary of the roles. Null (default): no boundary"
  type        = string
  default     = null
}
