# A group of VMs (cluster nodes, Nexus or the jump host): each group is its own Atmos component and state.
# Without public = true a VM gets no external IP and, as the network has no Cloud NAT, no Internet access.
locals {
  tag = "${var.environment}-${var.name}"

  # Data disks per VM after the override (null inherits the group, {} means none).
  vm_disks = { for vm, v in var.vms : vm => v.data_disks == null ? var.data_disks : v.data_disks }

  # Disk keys of a VM ordered by slot, so the attachment order and the output are stable.
  vm_disk_keys = {
    for vm, disks in local.vm_disks : vm => [
      for s in sort([for k, d in disks : format("%02d/%s", d.slot, k)]) : split("/", s)[1]
    ]
  }

  data_disks = {
    for pair in flatten([
      for vm, disks in local.vm_disks : [for k, d in disks : merge(d, { vm = vm, key = k })]
    ]) : "${pair.vm}/${pair.key}" => pair
  }

  fixed_ips = { for vm, v in var.vms : vm => v if v.private_ip != null }
}

resource "google_compute_address" "internal" {
  for_each = local.fixed_ips

  name         = "${var.environment}-${each.key}"
  region       = var.region
  address_type = "INTERNAL"
  subnetwork   = var.subnet_ids[each.value.subnet]
  address      = each.value.private_ip
}

resource "google_compute_disk" "data" {
  for_each = local.data_disks

  name   = "${var.environment}-${each.value.vm}-${each.value.key}"
  zone   = var.location
  type   = coalesce(each.value.type, "pd-balanced")
  size   = each.value.size_gb
  labels = local.cost_tags

  dynamic "disk_encryption_key" {
    for_each = var.kms_key_self_link == null ? [] : [var.kms_key_self_link]
    content {
      kms_key_self_link = disk_encryption_key.value
    }
  }

  lifecycle {
    precondition {
      condition     = length([for k, d in local.vm_disks[each.value.vm] : k if d.slot == each.value.slot]) == 1
      error_message = "data_disks: slots must be unique per VM."
    }
    precondition {
      condition     = each.value.mount_path == null || length([for k, d in local.vm_disks[each.value.vm] : k if d.mount_path == each.value.mount_path]) == 1
      error_message = "data_disks: mount_path must be unique per VM."
    }
    precondition {
      condition     = length("${var.environment}-${each.value.vm}-${each.value.key}") <= 63 && can(regex("^[a-z]([-a-z0-9]*[a-z0-9])?$", "${var.environment}-${each.value.vm}-${each.value.key}"))
      error_message = "The disk name <environment>-<vm>-<disk> must be a valid Google Cloud resource name of at most 63 characters."
    }
  }
}

# Kubernetes, etcd and the CNI (including IPIP/VXLAN) inside the group.
resource "google_compute_firewall" "internal" {
  name        = "${local.tag}-internal"
  network     = var.vpc_id
  source_tags = [local.tag]
  target_tags = [local.tag]

  allow {
    protocol = "all"
  }
}

resource "google_compute_firewall" "ports" {
  name          = "${local.tag}-ports"
  network       = var.vpc_id
  source_ranges = var.allowed_cidrs
  target_tags   = [local.tag]

  allow {
    protocol = "tcp"
    ports    = [for port in var.ports : tostring(port)]
  }
}

# ponytail: metadata ssh-keys is ignored when the project enforces OS Login.
resource "google_compute_instance" "vm" {
  for_each = var.vms

  name         = "${var.environment}-${each.key}"
  zone         = var.location
  machine_type = each.value.instance_type
  tags         = [local.tag]

  # Needed to change the service account of a running VM (the VM is stopped for the change).
  allow_stopping_for_update = var.service_account == null ? null : true

  boot_disk {
    initialize_params {
      image = var.image
      type  = var.boot_disk_type
      size  = each.value.volume_size
      # default_labels do not reach the boot disk. initialize_params is ForceNew, so the labels are set on new VMs
      # only (ignore_changes below): adding them must not recreate running VMs.
      labels = local.cost_tags
    }
  }

  network_interface {
    subnetwork = var.subnet_ids[each.value.subnet]
    network_ip = each.value.private_ip == null ? null : google_compute_address.internal[each.key].address

    dynamic "access_config" {
      for_each = var.public ? [1] : []
      content {}
    }
  }

  # Inline, so that a later plan does not detach the disks.
  dynamic "attached_disk" {
    for_each = local.vm_disk_keys[each.key]
    content {
      source      = google_compute_disk.data["${each.key}/${attached_disk.value}"].self_link
      device_name = attached_disk.value
    }
  }

  dynamic "service_account" {
    for_each = var.service_account == null ? [] : [var.service_account]
    content {
      email  = service_account.value.email
      scopes = service_account.value.scopes
    }
  }

  metadata = {
    ssh-keys = "ubuntu:${var.ssh_public_key}"
  }

  labels = {
    role = replace(join("_", concat([var.name], each.value.roles)), "-", "_")
  }

  lifecycle {
    ignore_changes = [boot_disk[0].initialize_params[0].labels]
  }
}
