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

variable "plans" {
  description = "Backup plans by name. A resource joins a plan through the tag `backup-plan = <name>` (the `backup_plan` var of `aws/nexus` and `aws/vms`) or through `resource_arns`. A rule copies to `copy_to_vault_arn` when it is set"
  type = map(object({
    rules = map(object({
      schedule                  = string
      start_window_minutes      = optional(number, 60)
      completion_window_minutes = optional(number, 180)
      cold_storage_after_days   = optional(number)
      delete_after_days         = number
      copy_to_vault_arn         = optional(string)
      copy_delete_after_days    = optional(number)
    }))
    resource_arns = optional(list(string), [])
  }))
  default = {}

  validation {
    condition = alltrue(flatten([
      for p in values(var.plans) : [
        for r in values(p.rules) :
        r.cold_storage_after_days == null || r.delete_after_days >= r.cold_storage_after_days + 90
      ]
    ]))
    error_message = "plans: delete_after_days must be at least cold_storage_after_days + 90 (AWS Backup keeps cold storage 90 days at least)."
  }

  validation {
    condition = alltrue(flatten([
      for p in values(var.plans) : [for r in values(p.rules) : can(regex("^cron\\(.+\\)$", r.schedule))]
    ]))
    error_message = "plans: schedule must be an AWS cron expression, for example `cron(0 3 * * ? *)`."
  }
}

variable "vault_lock" {
  description = "Vault lock in governance mode (removable by an IAM principal with the right permission), or null for none. A compliance lock is not offered: it cannot be removed and would keep the vault forever"
  type = object({
    min_retention_days = number
    max_retention_days = number
  })
  default = null
}

variable "force_destroy" {
  description = "Delete the recovery points with the vault on destroy. Off for real stacks; the lab turns it on so that destroy leaves no vault behind"
  type        = bool
  default     = false
}

variable "kms_deletion_window_days" {
  description = "Days before a deleted KMS key of the vault is removed (7 to 30); a destroy can be undone in that time"
  type        = number
  default     = 30

  validation {
    condition     = var.kms_deletion_window_days >= 7 && var.kms_deletion_window_days <= 30
    error_message = "kms_deletion_window_days must be between 7 and 30."
  }
}
