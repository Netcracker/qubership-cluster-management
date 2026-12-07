# Same output in every <cloud>/vms component; the kubemarine component and local/lab.sh consume it.
output "vms" {
  description = "The created VMs: name, roles, address (public or private, by `public`) and internal address"
  value = [
    for name, vm in var.vms : {
      name             = name
      roles            = vm.roles
      address          = var.public ? google_compute_instance.vm[name].network_interface[0].access_config[0].nat_ip : google_compute_instance.vm[name].network_interface[0].network_ip
      internal_address = google_compute_instance.vm[name].network_interface[0].network_ip
    }
  ]
}

output "disks" {
  description = "Data disks by VM name, ordered by slot: key, slot, mount path and the stable device path in the guest"
  value = {
    for name, keys in local.vm_disk_keys : name => [
      for k in keys : {
        key        = k
        slot       = local.vm_disks[name][k].slot
        mount_path = local.vm_disks[name][k].mount_path
        device     = "/dev/disk/by-id/google-${k}"
      }
    ]
  }
}
