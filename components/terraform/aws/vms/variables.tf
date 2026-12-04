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

variable "name" {
  description = "Group name: resource name prefix and the first Role tag"
  type        = string
}

variable "vpc_id" {
  description = "ID of the VPC of the VMs"
  type        = string
}

variable "subnet_ids" {
  description = "IDs of the subnets, by subnet key"
  type        = map(string)
}

variable "ami_id" {
  description = "ID of the machine image of the VMs"
  type        = string
}

variable "ssh_public_key" {
  description = "Public half of the SOPS-stored key (TF_VAR_ssh_public_key from sops exec-env)"
  type        = string
}

variable "vms" {
  description = "VMs by name; roles are Kubemarine roles (balancer, control-plane, worker) or empty"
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
    condition = alltrue(flatten([
      for vm in values(var.vms) : [for k, d in coalesce(vm.data_disks, {}) : can(regex("^[a-z][a-z0-9-]{0,30}$", k))]
    ]))
    error_message = "vms: data_disks keys must match ^[a-z][a-z0-9-]{0,30}$."
  }

  validation {
    condition = alltrue(flatten([
      for vm in values(var.vms) : [for d in values(coalesce(vm.data_disks, {})) : d.size_gb >= 1 && floor(d.size_gb) == d.size_gb]
    ]))
    error_message = "vms: data_disks size_gb must be a whole number of at least 1."
  }

  validation {
    condition = alltrue(flatten([
      for vm in values(var.vms) : [for d in values(coalesce(vm.data_disks, {})) : d.slot >= 0 && d.slot <= 10 && floor(d.slot) == d.slot]
    ]))
    error_message = "vms: data_disks slot must be a whole number from 0 to 10."
  }

  validation {
    condition = alltrue([
      for vm in values(var.vms) :
      length(distinct([for d in values(coalesce(vm.data_disks, {})) : d.slot])) == length(coalesce(vm.data_disks, {}))
    ])
    error_message = "vms: data_disks slots must be unique per VM."
  }

  validation {
    condition = alltrue(flatten([
      for vm in values(var.vms) : [for d in values(coalesce(vm.data_disks, {})) : d.mount_path == null || can(regex("^(/[A-Za-z0-9_][A-Za-z0-9._-]*)+$", d.mount_path))]
    ]))
    error_message = "vms: data_disks mount_path must be an absolute path of plain components matching ^(/[A-Za-z0-9_][A-Za-z0-9._-]*)+$ (so not /). The guest disk step also refuses system directories (/bin, /boot, /dev, /etc, /home, /lib, /opt, /proc, /root, /run, /srv, /sys, /tmp, /usr, /var, /var/lib, /var/log and paths under /boot, /dev, /etc, /proc, /run, /sys, /usr)."
  }

  validation {
    condition = alltrue([
      for vm in values(var.vms) :
      length(distinct([for d in values(coalesce(vm.data_disks, {})) : d.mount_path if d.mount_path != null])) ==
      length([for d in values(coalesce(vm.data_disks, {})) : d.mount_path if d.mount_path != null])
    ])
    error_message = "vms: data_disks mount_path must be unique per VM."
  }

  validation {
    condition = alltrue(flatten([
      for vm in values(var.vms) : [for d in values(coalesce(vm.data_disks, {})) : d.type == null || contains(["gp3", "gp2", "io1", "io2", "st1", "sc1"], d.type)]
    ]))
    error_message = "vms: data_disks type must be one of gp3, gp2, io1, io2, st1, sc1."
  }

  validation {
    condition = alltrue(flatten([
      for vm in values(var.vms) : [for d in values(coalesce(vm.data_disks, {})) : d.iops == null || contains(["gp3", "io1", "io2"], coalesce(d.type, "gp3"))]
    ]))
    error_message = "vms: data_disks iops is allowed only for the types gp3, io1 and io2."
  }

  validation {
    condition = alltrue(flatten([
      for vm in values(var.vms) : [for d in values(coalesce(vm.data_disks, {})) : d.throughput == null || coalesce(d.type, "gp3") == "gp3"]
    ]))
    error_message = "vms: data_disks throughput is allowed only for the type gp3."
  }

  validation {
    condition = alltrue(flatten([
      for vm in values(var.vms) : [for d in values(coalesce(vm.data_disks, {})) : d.caching == null]
    ]))
    error_message = "vms: data_disks caching is not supported on AWS."
  }
}

variable "public" {
  description = "Give the VMs public IPs; the subnet must route to the Internet"
  type        = bool
  default     = false
}

variable "ports" {
  description = "TCP ports open to `allowed_cidrs`"
  type        = list(number)
  default     = [22]
}

variable "allowed_cidrs" {
  description = "Sources for ports: the VPC CIDR for private groups, operator CIDRs for the jump host"
  type        = list(string)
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

variable "backup_plan" {
  description = "Name of the AWS Backup plan of `aws/backup` that takes the VMs (the tag `backup-plan`), or null for no backup"
  type        = string
  default     = null
}

variable "data_disks" {
  description = "Data disks of every VM of the group by name (the device key); a VM overrides the whole map with `vms.<vm>.data_disks`, `{}` means no disks; `slot` (0 to 10) fixes the device name `/dev/sdf` to `/dev/sdp`"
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
    error_message = "data_disks: keys must match ^[a-z][a-z0-9-]{0,30}$."
  }

  validation {
    condition     = alltrue([for d in values(var.data_disks) : d.size_gb >= 1 && floor(d.size_gb) == d.size_gb])
    error_message = "data_disks: size_gb must be a whole number of at least 1."
  }

  validation {
    condition     = alltrue([for d in values(var.data_disks) : d.slot >= 0 && d.slot <= 10 && floor(d.slot) == d.slot])
    error_message = "data_disks: slot must be a whole number from 0 to 10."
  }

  validation {
    condition     = length(distinct([for d in values(var.data_disks) : d.slot])) == length(var.data_disks)
    error_message = "data_disks: slots must be unique per VM."
  }

  validation {
    condition     = alltrue([for d in values(var.data_disks) : d.mount_path == null || can(regex("^(/[A-Za-z0-9_][A-Za-z0-9._-]*)+$", d.mount_path))])
    error_message = "data_disks: mount_path must be an absolute path of plain components matching ^(/[A-Za-z0-9_][A-Za-z0-9._-]*)+$ (so not /). The guest disk step also refuses system directories (/bin, /boot, /dev, /etc, /home, /lib, /opt, /proc, /root, /run, /srv, /sys, /tmp, /usr, /var, /var/lib, /var/log and paths under /boot, /dev, /etc, /proc, /run, /sys, /usr)."
  }

  validation {
    condition = (
      length(distinct([for d in values(var.data_disks) : d.mount_path if d.mount_path != null])) ==
      length([for d in values(var.data_disks) : d.mount_path if d.mount_path != null])
    )
    error_message = "data_disks: mount_path must be unique per VM."
  }

  validation {
    condition     = alltrue([for d in values(var.data_disks) : d.type == null || contains(["gp3", "gp2", "io1", "io2", "st1", "sc1"], d.type)])
    error_message = "data_disks: type must be one of gp3, gp2, io1, io2, st1, sc1."
  }

  validation {
    condition     = alltrue([for d in values(var.data_disks) : d.iops == null || contains(["gp3", "io1", "io2"], coalesce(d.type, "gp3"))])
    error_message = "data_disks: iops is allowed only for the types gp3, io1 and io2."
  }

  validation {
    condition     = alltrue([for d in values(var.data_disks) : d.throughput == null || coalesce(d.type, "gp3") == "gp3"])
    error_message = "data_disks: throughput is allowed only for the type gp3."
  }

  validation {
    condition     = alltrue([for d in values(var.data_disks) : d.caching == null])
    error_message = "data_disks: caching is not supported on AWS."
  }
}

variable "kms_key_arn" {
  description = "ARN of the KMS key of the data disks, null for the AWS managed key; the root disk is not affected, and changing it replaces the data volumes (data loss)"
  type        = string
  default     = null
}

variable "root_volume_type" {
  description = "Volume type of the root disks, null keeps the type of the machine image"
  type        = string
  default     = null

  validation {
    condition     = var.root_volume_type == null || contains(["gp3", "gp2", "io1", "io2", "st1", "sc1"], coalesce(var.root_volume_type, "gp3"))
    error_message = "root_volume_type must be one of gp3, gp2, io1, io2, st1, sc1."
  }
}

variable "root_iops" {
  description = "IOPS of the root disks (gp3, io1, io2), null keeps the default; needs `root_volume_type`"
  type        = number
  default     = null
}

variable "root_throughput" {
  description = "Throughput of the root disks in MiB/s (gp3 only), null keeps the default; needs `root_volume_type`"
  type        = number
  default     = null
}

variable "iam_instance_profile" {
  description = "Name of the IAM instance profile of the VMs, null for none"
  type        = string
  default     = null
}

variable "metadata_hop_limit" {
  description = "Hop limit of the instance metadata (IMDS) responses; 2 lets pods without host networking reach IMDS, set 1 when no pod needs IMDS: pods then cannot use the instance profile"
  type        = number
  default     = 2

  validation {
    condition     = var.metadata_hop_limit >= 1 && var.metadata_hop_limit <= 64 && floor(var.metadata_hop_limit) == var.metadata_hop_limit
    error_message = "metadata_hop_limit must be a whole number from 1 to 64."
  }
}

variable "user_data" {
  description = "User data of the VMs (plain text), null for none; a change stops and starts the VMs in place. Not for secrets: the value is stored in the state, shown in plans and readable from IMDS by every process on the VM"
  type        = string
  default     = null
}

variable "security_group_ids" {
  description = "IDs of existing security groups of the VMs; null creates its own security group and rules, a list uses exactly these groups and creates no security group and no rule. Set at installation. Setting it on an applied stack that created the security group plans its deletion; run `task test:upgrade-plan STRICT=true` first."
  type        = list(string)
  default     = null

  validation {
    condition     = var.security_group_ids == null ? true : (length(var.security_group_ids) > 0 && alltrue([for id in var.security_group_ids : can(regex("^sg-[0-9a-f]+$", id))]))
    error_message = "security_group_ids must be null or a non-empty list of IDs matching ^sg-[0-9a-f]+$ (an empty string is not allowed)."
  }
}
