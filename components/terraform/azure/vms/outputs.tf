# Same output in every <cloud>/vms component; the kubemarine component and local/lab.sh consume it.
output "vms" {
  description = "The created VMs: name, roles, address (public or private, by `public`) and internal address"
  value = [
    for name, vm in var.vms : {
      name             = name
      roles            = vm.roles
      address          = var.public ? azurerm_public_ip.vm[name].ip_address : azurerm_linux_virtual_machine.vm[name].private_ip_address
      internal_address = azurerm_linux_virtual_machine.vm[name].private_ip_address
    }
  ]
}

output "disks" {
  description = "Data disks per VM, sorted by slot: disk name, slot, `mount_path` and the stable guest device path"
  value = {
    for name, disks in local.vm_data_disks : name => flatten([
      for s in range(11) : [
        for k, d in disks : {
          key        = k
          slot       = d.slot
          mount_path = d.mount_path
          device     = "/dev/disk/azure/scsi1/lun${d.slot}"
        } if d.slot == s
      ]
    ])
  }
}
