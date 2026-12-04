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
  description = "Resource group of the registry"
  type        = string
}

variable "name" {
  description = "Registry name (5-50 letters and digits, unique in Azure); null derives it from `environment`"
  type        = string
  default     = null

  validation {
    condition     = var.name == null || can(regex("^[a-zA-Z0-9]{5,50}$", coalesce(var.name, "xxxxx")))
    error_message = "name must be 5 to 50 letters and digits."
  }
}

variable "sku" {
  description = "Registry SKU: `Basic`, `Standard` or `Premium` (private endpoints and geo-replication need Premium)"
  type        = string
  default     = "Standard"

  validation {
    condition     = contains(["Basic", "Standard", "Premium"], var.sku)
    error_message = "sku must be Basic, Standard or Premium."
  }
}

variable "public_network_access_enabled" {
  description = "Reach the registry from public networks; a private registry needs the Premium SKU and a private endpoint"
  type        = bool
  default     = true
}

variable "kubelet_identity_object_id" {
  description = "Kubelet identity of the AKS cluster (`azure/kubernetes` output), which gets AcrPull; null for none"
  type        = string
  default     = null
}

variable "role_assignments" {
  description = "Further role assignments on the registry, for example AcrPush for a CI identity"
  type = list(object({
    principal_id         = string
    role_definition_name = string
  }))
  default = []
}
