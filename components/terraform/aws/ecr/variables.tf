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
  description = "ECR repositories by name. Tags are immutable and images scanned on push by default; the lifecycle policy keeps the last `keep_last_images` tagged images and expires untagged ones after `expire_untagged_after_days`. `pull_principals` are IAM ARNs allowed to pull"
  type = map(object({
    image_tag_mutability       = optional(string, "IMMUTABLE")
    scan_on_push               = optional(bool, true)
    force_delete               = optional(bool, false)
    keep_last_images           = optional(number, 30)
    expire_untagged_after_days = optional(number, 7)
    pull_principals            = optional(list(string), [])
  }))
  default = {}

  validation {
    condition     = alltrue([for r in values(var.repositories) : contains(["IMMUTABLE", "MUTABLE"], r.image_tag_mutability)])
    error_message = "repositories: image_tag_mutability must be IMMUTABLE or MUTABLE."
  }
}

variable "kms_key_arn" {
  description = "KMS key that encrypts the repositories; null uses the AWS managed key of ECR"
  type        = string
  default     = null
}

variable "scan_type" {
  description = "Registry scanning: `BASIC` (on push) or `ENHANCED` (continuous, Amazon Inspector); null leaves the registry setting as it is"
  type        = string
  default     = null

  validation {
    condition     = var.scan_type == null || contains(["BASIC", "ENHANCED"], coalesce(var.scan_type, "BASIC"))
    error_message = "scan_type must be BASIC, ENHANCED or null."
  }
}

variable "replication_regions" {
  description = "Regions the registry replicates every repository to; empty for none"
  type        = list(string)
  default     = []
}
