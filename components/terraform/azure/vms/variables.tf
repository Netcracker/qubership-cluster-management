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
variable "name" {
  description = "Group name: resource name prefix and the first Role tag"
  type        = string
}

variable "resource_group_name" {
  description = "Resource group of the VMs"
  type        = string
}
variable "subnet_ids" {
  description = "IDs of the subnets, by subnet key"
  type        = map(string)
}
variable "image" {
  description = "Marketplace image of the VMs: publisher, offer, SKU and version"
  type        = object({ publisher = string, offer = string, sku = string, version = string })
  default = {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
}
variable "ssh_public_key" {
  description = "Public half of the SOPS-stored key (TF_VAR_ssh_public_key from sops exec-env)"
  type        = string
}
variable "vms" {
  description = "VMs by name; roles are Kubemarine roles or empty; `instance_type` is the VM size; `private_ip` fixes the address; `data_disks` replaces the group `data_disks` (null inherits, `{}` means none)"
  type = map(object({
    roles         = optional(list(string), [])
    instance_type = string
    subnet        = string
    volume_size   = optional(number, 50)
    private_ip    = optional(string)
    data_disks = optional(map(object({
      size_gb    = number
      slot       = number
      type       = optional(string)
      iops       = optional(number)
      throughput = optional(number)
      caching    = optional(string)
      mount_path = optional(string)
    })))
  }))

  validation {
    condition     = alltrue([for vm in values(var.vms) : vm.private_ip == null || (can(cidrhost("${vm.private_ip}/32", 0)) && !strcontains(vm.private_ip, ":"))])
    error_message = "vms: private_ip must be an IPv4 address."
  }

  validation {
    condition     = alltrue([for vm in values(var.vms) : vm.data_disks == null ? true : alltrue([for k in keys(vm.data_disks) : can(regex("^[a-z][a-z0-9-]{0,30}$", k))])])
    error_message = "vms: disk keys must match ^[a-z][a-z0-9-]{0,30}$."
  }

  validation {
    condition     = alltrue([for vm in values(var.vms) : vm.data_disks == null ? true : alltrue([for x in values(vm.data_disks) : x.size_gb >= 1 && floor(x.size_gb) == x.size_gb])])
    error_message = "vms: data_disks size_gb must be a whole number of at least 1."
  }

  validation {
    condition     = alltrue([for vm in values(var.vms) : vm.data_disks == null ? true : alltrue([for x in values(vm.data_disks) : x.slot >= 0 && x.slot <= 10 && x.slot == floor(x.slot)])])
    error_message = "vms: disk slots must be whole numbers from 0 to 10."
  }

  validation {
    condition     = alltrue([for vm in values(var.vms) : vm.data_disks == null ? true : length(distinct([for x in values(vm.data_disks) : x.slot])) == length(vm.data_disks)])
    error_message = "vms: data_disks slots must be unique per VM."
  }

  validation {
    condition     = alltrue([for vm in values(var.vms) : vm.data_disks == null ? true : alltrue([for x in values(vm.data_disks) : x.mount_path == null || can(regex("^(/[A-Za-z0-9_][A-Za-z0-9._-]*)+$", x.mount_path))])])
    error_message = "vms: data_disks mount_path must be an absolute path of plain components matching ^(/[A-Za-z0-9_][A-Za-z0-9._-]*)+$ (so not /). The guest disk step also refuses system directories (/bin, /boot, /dev, /etc, /home, /lib, /opt, /proc, /root, /run, /srv, /sys, /tmp, /usr, /var, /var/lib, /var/log and paths under /boot, /dev, /etc, /proc, /run, /sys, /usr)."
  }

  validation {
    condition     = alltrue([for vm in values(var.vms) : vm.data_disks == null ? true : length(distinct([for x in values(vm.data_disks) : x.mount_path if x.mount_path != null])) == length([for x in values(vm.data_disks) : x.mount_path if x.mount_path != null])])
    error_message = "vms: data_disks mount_path must be unique per VM."
  }

  validation {
    condition     = alltrue([for vm in values(var.vms) : vm.data_disks == null ? true : alltrue([for x in values(vm.data_disks) : contains(["Standard_LRS", "StandardSSD_LRS", "Premium_LRS"], coalesce(x.type, "StandardSSD_LRS"))])])
    error_message = "vms: disk type must be Standard_LRS, StandardSSD_LRS or Premium_LRS."
  }

  validation {
    condition     = alltrue([for vm in values(var.vms) : vm.data_disks == null ? true : alltrue([for x in values(vm.data_disks) : x.iops == null && x.throughput == null])])
    error_message = "vms: iops and throughput are not supported."
  }

  validation {
    condition     = alltrue([for vm in values(var.vms) : vm.data_disks == null ? true : alltrue([for x in values(vm.data_disks) : contains(["None", "ReadOnly", "ReadWrite"], coalesce(x.caching, "None"))])])
    error_message = "vms: caching must be None, ReadOnly or ReadWrite."
  }
}
variable "public" {
  description = "Give the VMs public IPs"
  type        = bool
  default     = false
}
variable "ports" {
  description = "TCP ports open to `allowed_cidrs`"
  type        = list(number)
  default     = [22]
}
variable "allowed_cidrs" {
  description = "Sources for ports: the VNet CIDR for private groups, operator CIDRs for the jump host"
  type        = list(string)
}

variable "backup_policies" {
  description = "The `policies` output of `azure/backup`: resource group, vault name and policy ID per policy name"
  type = map(object({
    resource_group_name = string
    vault_name          = string
    policy_id           = string
  }))
  default  = {}
  nullable = false
}

variable "backup_policy" {
  description = "Name of the policy in `backup_policies` that backs up every VM of the group, or null for no backup"
  type        = string
  default     = null

  validation {
    condition     = var.backup_policy == null || contains(keys(var.backup_policies), coalesce(var.backup_policy, "-"))
    error_message = "backup_policy must name an entry of backup_policies."
  }
}

variable "data_disks" {
  description = "Data disks of every VM of the group by disk name; `slot` is the LUN, `type` is a managed disk type (default `StandardSSD_LRS`), `caching` defaults to `None` (Azure recommends `None` for write-heavy disks such as etcd; `ReadOnly` and `ReadWrite` are allowed), `mount_path` is used by the guest disk step"
  type = map(object({
    size_gb    = number
    slot       = number
    type       = optional(string)
    iops       = optional(number)
    throughput = optional(number)
    caching    = optional(string)
    mount_path = optional(string)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for k in keys(var.data_disks) : can(regex("^[a-z][a-z0-9-]{0,30}$", k))])
    error_message = "data_disks: disk keys must match ^[a-z][a-z0-9-]{0,30}$."
  }

  validation {
    condition     = alltrue([for x in values(var.data_disks) : x.size_gb >= 1 && floor(x.size_gb) == x.size_gb])
    error_message = "data_disks: size_gb must be a whole number of at least 1."
  }

  validation {
    condition     = alltrue([for x in values(var.data_disks) : x.slot >= 0 && x.slot <= 10 && x.slot == floor(x.slot)])
    error_message = "data_disks: disk slots must be whole numbers from 0 to 10."
  }

  validation {
    condition     = length(distinct([for x in values(var.data_disks) : x.slot])) == length(var.data_disks)
    error_message = "data_disks: slots must be unique per VM."
  }

  validation {
    condition     = alltrue([for x in values(var.data_disks) : x.mount_path == null || can(regex("^(/[A-Za-z0-9_][A-Za-z0-9._-]*)+$", x.mount_path))])
    error_message = "data_disks: mount_path must be an absolute path of plain components matching ^(/[A-Za-z0-9_][A-Za-z0-9._-]*)+$ (so not /). The guest disk step also refuses system directories (/bin, /boot, /dev, /etc, /home, /lib, /opt, /proc, /root, /run, /srv, /sys, /tmp, /usr, /var, /var/lib, /var/log and paths under /boot, /dev, /etc, /proc, /run, /sys, /usr)."
  }

  validation {
    condition     = length(distinct([for x in values(var.data_disks) : x.mount_path if x.mount_path != null])) == length([for x in values(var.data_disks) : x.mount_path if x.mount_path != null])
    error_message = "data_disks: mount_path must be unique per VM."
  }

  validation {
    condition     = alltrue([for x in values(var.data_disks) : contains(["Standard_LRS", "StandardSSD_LRS", "Premium_LRS"], coalesce(x.type, "StandardSSD_LRS"))])
    error_message = "data_disks: disk type must be Standard_LRS, StandardSSD_LRS or Premium_LRS."
  }

  validation {
    condition     = alltrue([for x in values(var.data_disks) : x.iops == null && x.throughput == null])
    error_message = "data_disks: iops and throughput are not supported."
  }

  validation {
    condition     = alltrue([for x in values(var.data_disks) : contains(["None", "ReadOnly", "ReadWrite"], coalesce(x.caching, "None"))])
    error_message = "data_disks: caching must be None, ReadOnly or ReadWrite."
  }
}

variable "disk_encryption_set_id" {
  description = "ID of the disk encryption set for the data disks, or null for platform-managed keys; the OS disks are not affected"
  type        = string
  default     = null
}

variable "os_disk_type" {
  description = "Storage account type of the OS disks (`Standard_LRS`, `StandardSSD_LRS` or `Premium_LRS`), or null for `StandardSSD_LRS`"
  type        = string
  default     = null

  validation {
    condition     = contains(["Standard_LRS", "StandardSSD_LRS", "Premium_LRS"], coalesce(var.os_disk_type, "StandardSSD_LRS"))
    error_message = "os_disk_type must be Standard_LRS, StandardSSD_LRS or Premium_LRS."
  }
}

variable "identity" {
  description = "Managed identity of the VMs: `type` is `SystemAssigned`, `UserAssigned` or `SystemAssigned, UserAssigned`; null for none"
  type = object({
    type         = string
    identity_ids = optional(list(string), [])
  })
  default = null

  validation {
    condition     = var.identity == null ? true : contains(["SystemAssigned", "UserAssigned", "SystemAssigned, UserAssigned"], var.identity.type)
    error_message = "identity.type must be SystemAssigned, UserAssigned or \"SystemAssigned, UserAssigned\"."
  }

  validation {
    condition     = var.identity == null ? true : (strcontains(var.identity.type, "UserAssigned") == (length(var.identity.identity_ids) > 0))
    error_message = "identity.identity_ids must be set exactly when identity.type includes UserAssigned."
  }
}

variable "boot_diagnostics" {
  description = "Enable boot diagnostics with a managed storage account"
  type        = bool
  default     = false
  nullable    = false
}

variable "encryption_at_host" {
  description = "Encrypt the temporary disks and caches on the VM host; needs the subscription feature `EncryptionAtHost`"
  type        = bool
  default     = false
  nullable    = false
}

variable "subnet_cidrs" {
  description = "CIDR blocks of the subnets by subnet key, used to check `private_ip`; a subnet that is not listed is not checked"
  type        = map(string)
  default     = {}
  nullable    = false
}
