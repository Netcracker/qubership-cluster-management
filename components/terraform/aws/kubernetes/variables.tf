variable "cloud" {
  description = "Cloud identifier, passed by Atmos from the stack context"
  type        = string
  default     = null
}

variable "stage" {
  description = "Stage name, passed by Atmos from the stack context"
  type        = string
}

variable "tenant" {
  description = "Customer identifier, passed by Atmos from the stack context"
  type        = string
  default     = null
}

variable "environment" {
  description = "Environment name; the names of the created resources start with it"
  type        = string
}

variable "subnet_ids" {
  description = "IDs of the subnets, by subnet key"
  type        = map(string)
}

variable "region" {
  description = "AWS region of the resources"
  type        = string
  default     = "us-east-1"
}

variable "local_endpoint" {
  description = "Floci endpoint of the local lab; null uses the real cloud APIs and the normal credential chain"
  type        = string
  default     = null
}

variable "public_access_cidrs" {
  description = "CIDR blocks allowed to reach the public Kubernetes API endpoint. Empty (default): no public endpoint, the API is reachable from inside the VPC only. The staging lab stacks set 0.0.0.0/0; staging-private leaves it empty"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.public_access_cidrs : can(cidrhost(c, 0))])
    error_message = "public_access_cidrs must be CIDR blocks, for example 203.0.113.0/24."
  }
}

variable "kubernetes_version" {
  description = "Kubernetes minor version of the cluster, for example `\"1.34\"`; null takes the EKS default"
  type        = string
  default     = null
}

variable "authentication_mode" {
  description = "EKS authentication mode: API (access entries only, the default) or API_AND_CONFIG_MAP while moving an older cluster"
  type        = string
  default     = "API"

  validation {
    condition     = contains(["API", "API_AND_CONFIG_MAP"], var.authentication_mode)
    error_message = "authentication_mode must be API or API_AND_CONFIG_MAP."
  }
}

variable "access_entries" {
  description = "IAM principals allowed to use the Kubernetes API (operators, runners), with an EKS access policy for the whole cluster"
  type = map(object({
    principal_arn = string
    policy_arn    = optional(string, "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy")
  }))
  default = {}
}

variable "addons" {
  description = "EKS managed add-ons by name. `before_nodes`: installed with the cluster (CNI, kube-proxy), otherwise after the node groups. `irsa_role`: a key of `irsa_roles`. `enabled`: false leaves the add-on unmanaged (its owner installed it); on an applied stack that managed it, this plans its deletion, so run `task test:upgrade-plan STRICT=true` first"
  type = map(object({
    version                     = optional(string)
    configuration_values        = optional(any, {})
    resolve_conflicts_on_update = optional(string, "OVERWRITE")
    preserve                    = optional(bool, true)
    before_nodes                = optional(bool, false)
    irsa_role                   = optional(string)
    enabled                     = optional(bool, true)
  }))
  default = {}
}

variable "irsa_enabled" {
  description = "Create the OIDC provider of the cluster and the roles of `irsa_roles`"
  type        = bool
  default     = false
}

variable "irsa_roles" {
  description = "IAM roles for service accounts by short name: namespace, service account and AWS managed policies"
  type = map(object({
    namespace       = string
    service_account = string
    policy_arns     = list(string)
  }))
  default = {}
}

variable "existing_cluster_name" {
  description = "Name of an EKS cluster created by someone else: it is read, and the cluster, its role, the secrets KMS key and the OIDC provider are not created. Null (default): this component creates the cluster. Set at installation. Setting it on an applied stack that created the cluster plans its deletion; run `task test:upgrade-plan STRICT=true` first"
  type        = string
  default     = null

  validation {
    condition     = var.existing_cluster_name == null || can(regex("^[0-9A-Za-z][A-Za-z0-9_-]{0,99}$", var.existing_cluster_name))
    error_message = "existing_cluster_name must be a valid EKS cluster name (1 to 100 characters: letters, digits, hyphen, underscore; the first is a letter or digit), or null."
  }
}

variable "irsa_role_arns" {
  description = "ARNs of IRSA roles created by someone else, by key of `irsa_roles`: such a role is not created and its ARN is used by the add-ons and the outputs. Set at installation. Setting a key on an applied stack that created that role plans its deletion; run `task test:upgrade-plan STRICT=true` first"
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for v in values(var.irsa_role_arns) : can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:role/.+$", v))])
    error_message = "Every value of irsa_role_arns must be an IAM role ARN, for example arn:aws:iam::123456789012:role/name."
  }
}

variable "create_irsa_roles" {
  description = "With existing_cluster_name, create the roles of `irsa_roles` that are not in `irsa_role_arns` instead of failing. For an owner that allows role creation; set irsa_permissions_boundary if the owner requires a permissions boundary"
  type        = bool
  default     = false
}

variable "node_role_arn" {
  description = "ARN of an IAM role for the nodes created by someone else: the node role and its policy attachments are not created. Set at installation. Setting it on an applied stack that created the node role plans its deletion; run `task test:upgrade-plan STRICT=true` first"
  type        = string
  default     = null

  validation {
    condition     = var.node_role_arn == null || can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:role/.+$", var.node_role_arn))
    error_message = "node_role_arn must be an IAM role ARN, for example arn:aws:iam::123456789012:role/name, or null."
  }
}

variable "create_node_role" {
  description = "With existing_cluster_name and node_groups, create the node role (and its policy attachments) when node_role_arn is not set, instead of failing. For an owner that allows role creation; set irsa_permissions_boundary if the owner requires a permissions boundary. Has no effect in full mode, which creates the node role as before"
  type        = bool
  default     = false
}

variable "irsa_permissions_boundary" {
  description = "ARN of an IAM policy set as the permissions boundary of the IAM roles this component creates (IRSA roles and the node role). Null (default): no boundary. Set at installation. Setting it on an applied stack changes the roles in place; run `task test:upgrade-plan STRICT=true` first"
  type        = string
  default     = null

  validation {
    condition     = var.irsa_permissions_boundary == null || can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:policy/.+$", var.irsa_permissions_boundary))
    error_message = "irsa_permissions_boundary must be an IAM policy ARN, for example arn:aws:iam::123456789012:policy/name, or null."
  }
}

variable "node_security_group_ids" {
  description = "Security groups added to the nodes of every node group (launch template), next to the cluster security group. Set at installation. Setting it on an applied stack replaces the launch templates; run `task test:upgrade-plan STRICT=true` first"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for s in var.node_security_group_ids : can(regex("^sg-[0-9a-f]+$", s))])
    error_message = "Every node_security_group_ids entry must be a security group id (sg-0123abcd...)."
  }
}

variable "kms_key_id" {
  description = "KMS key of the encrypted volumes of the nodes: a key ARN, alias name (alias/...) or alias ARN. Default: the AWS managed EBS key. Set at installation. Setting it on an applied stack replaces the launch templates; run `task test:upgrade-plan STRICT=true` first"
  type        = string
  default     = "alias/aws/ebs"

  validation {
    condition     = can(regex("^(arn:aws[a-z-]*:kms:.+|alias/.+)$", var.kms_key_id))
    error_message = "kms_key_id must be a key ARN (arn:aws:kms:...), an alias (alias/...) or an alias ARN."
  }
}

variable "node_group_defaults" {
  description = "Settings every node group takes unless it sets its own (stack catalog)"
  type = object({
    instance_type    = optional(string, "m6i.xlarge")
    min_size         = optional(number, 3)
    max_size         = optional(number, 3)
    desired_size     = optional(number, 3)
    capacity_type    = optional(string, "ON_DEMAND")
    root_volume_size = optional(number, 50)
    # Update and repair: safe defaults (one node at a time, no forced update, no automatic repair), overridden in the
    # stack. max_unavailable_percentage replaces max_unavailable when set.
    max_unavailable            = optional(number, 1)
    max_unavailable_percentage = optional(number)
    force_update_version       = optional(bool, false)
    auto_repair                = optional(bool, false)
    # AL2023 by default; Bottlerocket is also accepted. use_custom_ami: the launch template names the EKS image found by name (the
    # NodeConfig is then the only one on the node); pin ami_release_version, or a new image rolls the group on apply.
    ami_type            = optional(string, "AL2023_x86_64_STANDARD")
    use_custom_ami      = optional(bool, true)
    ami_release_version = optional(string)
    max_pods            = optional(number)
    kubelet_config      = optional(any, {})
  })
  default = {}
}

variable "node_groups" {
  description = "Managed node groups by short name. `subnets`: keys of `subnet_ids` (all when empty). `additional_volumes`: dedicated EBS volumes (for example for the container runtime and the kubelet). Empty (default): no node groups"
  type = map(object({
    instance_type              = optional(string)
    min_size                   = optional(number)
    max_size                   = optional(number)
    desired_size               = optional(number)
    capacity_type              = optional(string)
    root_volume_size           = optional(number)
    max_unavailable            = optional(number)
    max_unavailable_percentage = optional(number)
    force_update_version       = optional(bool)
    auto_repair                = optional(bool)
    ami_type                   = optional(string)
    use_custom_ami             = optional(bool)
    ami_release_version        = optional(string)
    max_pods                   = optional(number)
    kubelet_config             = optional(any)
    subnets                    = optional(list(string), [])
    labels                     = optional(map(string), {})
    taints = optional(list(object({
      key    = string
      value  = optional(string)
      effect = string
    })), [])
    additional_volumes = optional(list(object({
      block_device_name     = string
      volume_size           = number
      volume_type           = optional(string, "gp3")
      iops                  = optional(number, 3000)
      throughput            = optional(number, 125)
      delete_on_termination = optional(bool, true)
    })), [])
  }))
  default = {}
}

variable "service_cidr" {
  description = "Service CIDR for the node user data when the cluster does not report one (EKS always does; tests set it)"
  type        = string
  default     = null
}
