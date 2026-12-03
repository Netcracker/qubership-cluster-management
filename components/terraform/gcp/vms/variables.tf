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
  description = "Google Cloud region of the resources"
  type        = string
}
variable "project_id" {
  description = "Google Cloud project of the VMs"
  type        = string
}
variable "name" {
  description = "Group name: resource name prefix and network tag"
  type        = string
}

variable "location" {
  description = "Zone for the VMs"
  type        = string
}
variable "vpc_id" {
  description = "ID of the VPC network of the VMs"
  type        = string
}
variable "subnet_ids" {
  description = "IDs of the subnets, by subnet key"
  type        = map(string)
}
variable "image" {
  description = "Boot image of the VMs, as project/image or project/family"
  type        = string
  default     = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
}
variable "ssh_public_key" {
  description = "Public half of the SOPS-stored key (TF_VAR_ssh_public_key from sops exec-env)"
  type        = string
}
variable "vms" {
  description = "VMs by name; roles are Kubemarine roles or empty; `instance_type` is the machine type; `data_disks` overrides the group `data_disks` (null inherits, `{}` means none); `private_ip` reserves a fixed internal address"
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
    condition     = alltrue([for k in flatten([for vm in values(var.vms) : try(keys(vm.data_disks), [])]) : can(regex("^[a-z][a-z0-9-]{0,30}$", k))])
    error_message = "Data disk keys must match ^[a-z][a-z0-9-]{0,30}$."
  }
  validation {
    condition     = alltrue([for d in flatten([for vm in values(var.vms) : try(values(vm.data_disks), [])]) : d.size_gb >= 1 && floor(d.size_gb) == d.size_gb])
    error_message = "vms: data_disks size_gb must be a whole number of at least 1."
  }
  validation {
    condition     = alltrue([for d in flatten([for vm in values(var.vms) : try(values(vm.data_disks), [])]) : d.slot == floor(d.slot) && d.slot >= 0 && d.slot <= 10])
    error_message = "The slot of a data disk must be a whole number from 0 to 10."
  }
  validation {
    condition     = alltrue([for d in flatten([for vm in values(var.vms) : try(values(vm.data_disks), [])]) : d.mount_path == null || can(regex("^(/[A-Za-z0-9_][A-Za-z0-9._-]*)+$", d.mount_path))])
    error_message = "vms: data_disks mount_path must be an absolute path of plain components matching ^(/[A-Za-z0-9_][A-Za-z0-9._-]*)+$ (so not /). The guest disk step also refuses system directories (/bin, /boot, /dev, /etc, /home, /lib, /opt, /proc, /root, /run, /srv, /sys, /tmp, /usr, /var, /var/lib, /var/log and paths under /boot, /dev, /etc, /proc, /run, /sys, /usr)."
  }
  validation {
    condition     = alltrue([for d in flatten([for vm in values(var.vms) : try(values(vm.data_disks), [])]) : d.type == null ? true : contains(["pd-standard", "pd-balanced", "pd-ssd"], d.type)])
    error_message = "The type of a data disk must be pd-standard, pd-balanced or pd-ssd."
  }
  validation {
    condition     = alltrue([for d in flatten([for vm in values(var.vms) : try(values(vm.data_disks), [])]) : d.iops == null && d.throughput == null && d.caching == null])
    error_message = "Data disks on Google Cloud do not support iops, throughput or caching."
  }
  validation {
    condition     = alltrue([for vm in values(var.vms) : vm.private_ip == null || (can(cidrhost("${vm.private_ip}/32", 0)) && !strcontains(vm.private_ip, ":"))])
    error_message = "vms: private_ip must be an IPv4 address."
  }
}
variable "data_disks" {
  description = "Data disks of every VM, by disk key; a VM `data_disks` replaces this map (`{}` means none); `slot` (0 to 10) is stable and unique per VM, `mount_path` is used by a later guest step"
  type = map(object({
    size_gb    = number
    slot       = number
    type       = optional(string)
    iops       = optional(number)
    throughput = optional(number)
    caching    = optional(string)
    mount_path = optional(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for k in keys(var.data_disks) : can(regex("^[a-z][a-z0-9-]{0,30}$", k))])
    error_message = "Data disk keys must match ^[a-z][a-z0-9-]{0,30}$."
  }
  validation {
    condition     = alltrue([for d in values(var.data_disks) : d.size_gb >= 1 && floor(d.size_gb) == d.size_gb])
    error_message = "data_disks: size_gb must be a whole number of at least 1."
  }
  validation {
    condition     = alltrue([for d in values(var.data_disks) : d.slot == floor(d.slot) && d.slot >= 0 && d.slot <= 10])
    error_message = "The slot of a data disk must be a whole number from 0 to 10."
  }
  validation {
    condition     = alltrue([for d in values(var.data_disks) : d.mount_path == null || can(regex("^(/[A-Za-z0-9_][A-Za-z0-9._-]*)+$", d.mount_path))])
    error_message = "data_disks: mount_path must be an absolute path of plain components matching ^(/[A-Za-z0-9_][A-Za-z0-9._-]*)+$ (so not /). The guest disk step also refuses system directories (/bin, /boot, /dev, /etc, /home, /lib, /opt, /proc, /root, /run, /srv, /sys, /tmp, /usr, /var, /var/lib, /var/log and paths under /boot, /dev, /etc, /proc, /run, /sys, /usr)."
  }
  validation {
    condition     = alltrue([for d in values(var.data_disks) : d.type == null ? true : contains(["pd-standard", "pd-balanced", "pd-ssd"], d.type)])
    error_message = "The type of a data disk must be pd-standard, pd-balanced or pd-ssd."
  }
  validation {
    condition     = alltrue([for d in values(var.data_disks) : d.iops == null && d.throughput == null && d.caching == null])
    error_message = "Data disks on Google Cloud do not support iops, throughput or caching."
  }
}
variable "boot_disk_type" {
  description = "Type of the boot disks, for example `pd-ssd`; null keeps the provider default, and changing it replaces the VMs"
  type        = string
  default     = null
}
variable "service_account" {
  description = "Service account of the VMs with its access scopes; null attaches none"
  type = object({
    email  = string
    scopes = optional(list(string), ["cloud-platform"])
  })
  default = null
}
variable "kms_key_self_link" {
  description = "Cloud KMS key that encrypts the data disks; null keeps the Google-managed key, and the boot disks are not affected"
  type        = string
  default     = null
}
variable "public" {
  description = "Give the VMs external IPs"
  type        = bool
  default     = false
}
variable "ports" {
  description = "TCP ports open to `allowed_cidrs`"
  type        = list(number)
  default     = [22]
}
variable "allowed_cidrs" {
  description = "Sources for ports: the subnet CIDR for private groups, operator CIDRs for the jump host"
  type        = list(string)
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
