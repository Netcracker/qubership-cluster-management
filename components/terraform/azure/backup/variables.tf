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

variable "cloud" {
  description = "Cloud identifier, passed by Atmos from the stack context"
  type        = string
  default     = null
}

variable "environment" {
  description = "Environment name; the names of the created resources start with it"
  type        = string
}

variable "region" {
  description = "Azure region of the resources"
  type        = string
}

variable "resource_group_name" {
  description = "Resource group of the vault"
  type        = string
}

variable "storage_mode_type" {
  description = "Redundancy of the vault storage: `GeoRedundant`, `ZoneRedundant` or `LocallyRedundant`"
  type        = string
  default     = "GeoRedundant"

  validation {
    condition     = contains(["GeoRedundant", "ZoneRedundant", "LocallyRedundant"], var.storage_mode_type)
    error_message = "storage_mode_type must be GeoRedundant, ZoneRedundant or LocallyRedundant."
  }
}

variable "policies" {
  description = "VM backup policies (policy type V2) by name. `frequency` is `Daily` or `Weekly` (then `weekdays`); retention counts are days, weeks and months of recovery points. A VM group joins a policy through the `backup_policy` var of `azure/vms`"
  type = map(object({
    frequency                      = optional(string, "Daily")
    time                           = optional(string, "03:00")
    weekdays                       = optional(list(string), [])
    instant_restore_retention_days = optional(number, 7)
    retention_daily_count          = optional(number)
    retention_weekly = optional(object({
      count    = number
      weekdays = list(string)
    }))
    retention_monthly = optional(object({
      count    = number
      weekdays = list(string)
      weeks    = list(string)
    }))
  }))
  default = {}

  validation {
    condition     = alltrue([for p in values(var.policies) : contains(["Daily", "Weekly"], p.frequency)])
    error_message = "policies: frequency must be Daily or Weekly."
  }

  validation {
    condition     = alltrue([for p in values(var.policies) : p.frequency != "Daily" || p.retention_daily_count != null])
    error_message = "policies: a Daily policy needs retention_daily_count."
  }

  validation {
    condition     = alltrue([for p in values(var.policies) : p.frequency != "Weekly" || (length(p.weekdays) > 0 && p.retention_weekly != null)])
    error_message = "policies: a Weekly policy needs weekdays and retention_weekly."
  }
}
