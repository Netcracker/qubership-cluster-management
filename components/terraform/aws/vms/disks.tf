locals {
  # The disks of a VM: its own map when set (`{}` means none), otherwise the group map.
  vm_disks = {
    for name, vm in var.vms : name => vm.data_disks != null ? vm.data_disks : var.data_disks
  }

  # One entry per disk, keyed "<vm>/<disk>".
  disks = merge([
    for name, disks in local.vm_disks : {
      for key, d in disks : "${name}/${key}" => merge(d, { vm = name, disk = key })
    }
  ]...)
}

# Data disks are separate resources: adding or removing one never touches the VM.
# Changing kms_key_id or shrinking size replaces the volume (data loss); a volume carries no backup-plan tag,
# because the backup of the tagged VM already includes its attached volumes.
resource "aws_ebs_volume" "data" {
  for_each = local.disks

  availability_zone = aws_instance.vm[each.value.vm].availability_zone
  size              = each.value.size_gb
  type              = coalesce(each.value.type, "gp3")
  iops              = each.value.iops
  throughput        = each.value.throughput
  encrypted         = true
  kms_key_id        = var.kms_key_arn

  tags = merge(local.cost_tags, {
    Name = "${var.environment}-${each.value.vm}-${each.value.disk}"
  })
}

# A changed slot changes the device name and replaces the attachment (detach and attach), not the volume.
resource "aws_volume_attachment" "data" {
  for_each = local.disks

  device_name = "/dev/sd${substr("fghijklmnop", each.value.slot, 1)}"
  volume_id   = aws_ebs_volume.data[each.key].id
  instance_id = aws_instance.vm[each.value.vm].id
}
