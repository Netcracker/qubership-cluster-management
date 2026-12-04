# Same output in every <cloud>/vms component; the kubemarine component and local/lab.sh consume it.
output "vms" {
  description = "The created VMs: name, roles, address (public or private, by `public`) and internal address"
  value = [
    for name, vm in var.vms : {
      name             = name
      roles            = vm.roles
      address          = var.public ? aws_instance.vm[name].public_ip : aws_instance.vm[name].private_ip
      internal_address = aws_instance.vm[name].private_ip
    }
  ]
}

# Per VM the data disks by slot; device is the stable path in the guest on Nitro instances (NVMe).
output "disks" {
  description = "Data disks by VM name, sorted by slot: key, slot, mount path and the device path in the guest"
  value = {
    for name, disks in local.vm_disks : name => [
      for slot in sort([for d in values(disks) : format("%02d", d.slot)]) : [
        for key, d in disks : {
          key        = key
          slot       = d.slot
          mount_path = d.mount_path
          device     = "/dev/disk/by-id/nvme-Amazon_Elastic_Block_Store_${replace(aws_ebs_volume.data["${name}/${key}"].id, "-", "")}"
        } if format("%02d", d.slot) == slot
      ][0]
    ]
  }
}
