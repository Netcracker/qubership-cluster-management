variable "cloud" {
  description = "Cloud identifier, passed by Atmos from the stack context"
  type        = string
  default     = null
}

variable "tenant" {
  description = "Customer identifier, passed by Atmos from the stack context"
  type        = string
  default     = null
}

variable "stage" {
  description = "Stage name, passed by Atmos from the stack context"
  type        = string
  default     = null
}

variable "environment" {
  description = "Environment name; the names of the created resources start with it"
  type        = string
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

variable "repositories" {
  description = "Repositories of the domain by name. `upstreams` are other repositories of this domain, searched in order; `external_connection` is a public source such as `public:npmjs`, `public:pypi` or `public:maven-central`"
  type = map(object({
    description         = optional(string)
    upstreams           = optional(list(string), [])
    external_connection = optional(string)
  }))
  default = {}

  validation {
    condition = alltrue([
      for r in values(var.repositories) : r.external_connection == null || can(regex("^public:", coalesce(r.external_connection, "public:")))
    ])
    error_message = "repositories: external_connection must be a public connection, for example public:npmjs."
  }

  validation {
    condition = alltrue(flatten([
      for r in values(var.repositories) : [
        for u in r.upstreams : contains([for k, x in var.repositories : k if length(x.upstreams) == 0], u)
      ]
    ]))
    error_message = "repositories: an upstream must be a repository of this list that has no upstreams itself."
  }
}

variable "read_principals" {
  description = "IAM ARNs allowed to read every repository of the domain (get a token, read packages)"
  type        = list(string)
  default     = []
}

variable "kms_deletion_window_days" {
  description = "Days before a deleted KMS key of the domain is removed (7 to 30)"
  type        = number
  default     = 30

  validation {
    condition     = var.kms_deletion_window_days >= 7 && var.kms_deletion_window_days <= 30
    error_message = "kms_deletion_window_days must be between 7 and 30."
  }
}
