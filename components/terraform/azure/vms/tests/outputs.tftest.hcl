mock_provider "azurerm" {
  mock_resource "azurerm_public_ip" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg/providers/Microsoft.Network/publicIPAddresses/ip", ip_address = "203.0.113.5" }
  }
  mock_resource "azurerm_network_interface" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg/providers/Microsoft.Network/networkInterfaces/nic" }
  }
  mock_resource "azurerm_network_security_group" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg/providers/Microsoft.Network/networkSecurityGroups/nsg" }
  }
  mock_resource "azurerm_linux_virtual_machine" {
    defaults = {
      private_ip_address = "10.0.0.5"
      id                 = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg/providers/Microsoft.Compute/virtualMachines/vm"
    }
  }
  mock_resource "azurerm_managed_disk" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg/providers/Microsoft.Compute/disks/disk" }
  }
}

variables {
  run_tags = {} # whatever TF_VAR_run_tags holds in this shell

  environment         = "t-s"
  region              = "northeurope"
  name                = "nodes"
  resource_group_name = "rg"
  subnet_ids          = { a = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/a" }
  ssh_public_key      = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICeTO2fHfUH3mH3AHcLdWKcWLFOtDcaTzcZE0SEVNmPm test"
  allowed_cidrs       = ["10.0.0.0/16"]
  vms = {
    cp-1 = { roles = ["control-plane", "worker"], instance_type = "Standard_D4s_v5", subnet = "a" }
  }
}

run "private" {
  assert {
    condition = jsonencode(output.vms) == jsonencode([{
      address          = "10.0.0.5"
      internal_address = "10.0.0.5"
      name             = "cp-1"
      roles            = ["control-plane", "worker"]
    }])
    error_message = "Unexpected vms output: ${jsonencode(output.vms)}"
  }

  assert {
    condition     = length(azurerm_public_ip.vm) == 0
    error_message = "A private group gets no public IPs"
  }
}

run "public" {
  variables {
    public = true
  }

  assert {
    condition     = output.vms[0].address == "203.0.113.5"
    error_message = "A public group reports its public address"
  }
}

run "backup" {
  variables {
    backup_policies = {
      daily = {
        resource_group_name = "rg"
        vault_name          = "t-s-backup"
        policy_id           = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg/providers/Microsoft.RecoveryServices/vaults/t-s-backup/backupPolicies/t-s-daily"
      }
    }
    backup_policy = "daily"
  }

  assert {
    condition     = length(azurerm_backup_protected_vm.vm) == 1 && azurerm_backup_protected_vm.vm["cp-1"].recovery_vault_name == "t-s-backup"
    error_message = "Every VM of the group is protected when backup is set"
  }
}

run "no_backup" {
  variables {
    backup_policies = {
      daily = {
        resource_group_name = "rg"
        vault_name          = "t-s-backup"
        policy_id           = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg/providers/Microsoft.RecoveryServices/vaults/t-s-backup/backupPolicies/t-s-daily"
      }
    }
    backup_policy = null
  }

  assert {
    condition     = length(azurerm_backup_protected_vm.vm) == 0
    error_message = "No protected VM without backup"
  }
}

run "unknown_backup_policy" {
  command = plan
  variables {
    backup_policy = "weekly"
  }
  expect_failures = [var.backup_policy]
}

run "old_inputs" {
  assert {
    condition = (
      azurerm_linux_virtual_machine.vm["cp-1"].os_disk[0].storage_account_type == "StandardSSD_LRS" &&
      azurerm_linux_virtual_machine.vm["cp-1"].os_disk[0].caching == "ReadWrite" &&
      azurerm_linux_virtual_machine.vm["cp-1"].os_disk[0].disk_size_gb == 50
    )
    error_message = "The OS disk keeps today's values"
  }

  assert {
    condition     = azurerm_network_interface.vm["cp-1"].ip_configuration[0].private_ip_address_allocation == "Dynamic"
    error_message = "The NIC address stays dynamic"
  }

  assert {
    condition     = length(azurerm_linux_virtual_machine.vm["cp-1"].identity) == 0 && length(azurerm_linux_virtual_machine.vm["cp-1"].boot_diagnostics) == 0
    error_message = "No identity and no boot diagnostics by default"
  }

  assert {
    condition     = azurerm_linux_virtual_machine.vm["cp-1"].encryption_at_host_enabled != true
    error_message = "Encryption at host is off by default"
  }

  assert {
    condition     = length(azurerm_managed_disk.data) == 0 && length(azurerm_virtual_machine_data_disk_attachment.data) == 0
    error_message = "No data disks by default"
  }

  assert {
    condition     = jsonencode(output.disks) == jsonencode({ cp-1 = [] })
    error_message = "Unexpected disks output: ${jsonencode(output.disks)}"
  }
}

run "disks_group_and_override" {
  variables {
    data_disks = {
      etcd = { size_gb = 20, slot = 0, type = "Premium_LRS", mount_path = "/var/lib/etcd" }
      data = { size_gb = 100, slot = 3, caching = "ReadOnly" }
    }
    disk_encryption_set_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg/providers/Microsoft.Compute/diskEncryptionSets/des"
    vms = {
      cp-1 = { roles = ["control-plane"], instance_type = "Standard_D4s_v5", subnet = "a" }
      w-1  = { roles = ["worker"], instance_type = "Standard_D4s_v5", subnet = "a", data_disks = {} }
      w-2  = { roles = ["worker"], instance_type = "Standard_D4s_v5", subnet = "a", data_disks = { scratch = { size_gb = 50, slot = 1, mount_path = "/scratch" } } }
    }
  }

  assert {
    condition     = jsonencode(sort(keys(azurerm_managed_disk.data))) == jsonencode(["cp-1/data", "cp-1/etcd", "w-2/scratch"])
    error_message = "Disks follow the group, the empty override and the different override"
  }

  assert {
    condition     = jsonencode(sort(keys(azurerm_virtual_machine_data_disk_attachment.data))) == jsonencode(["cp-1/data", "cp-1/etcd", "w-2/scratch"])
    error_message = "Every disk is attached"
  }

  assert {
    condition = (
      azurerm_managed_disk.data["cp-1/etcd"].name == "t-s-cp-1-etcd" &&
      azurerm_managed_disk.data["cp-1/etcd"].storage_account_type == "Premium_LRS" &&
      azurerm_managed_disk.data["cp-1/etcd"].disk_size_gb == 20 &&
      azurerm_managed_disk.data["cp-1/etcd"].create_option == "Empty" &&
      azurerm_managed_disk.data["cp-1/data"].storage_account_type == "StandardSSD_LRS" &&
      azurerm_managed_disk.data["cp-1/data"].disk_encryption_set_id == var.disk_encryption_set_id &&
      azurerm_managed_disk.data["cp-1/data"].tags["environment"] == "t-s"
    )
    error_message = "Managed disk settings and defaults"
  }

  assert {
    condition = (
      azurerm_virtual_machine_data_disk_attachment.data["cp-1/etcd"].lun == 0 &&
      azurerm_virtual_machine_data_disk_attachment.data["cp-1/etcd"].caching == "None" &&
      azurerm_virtual_machine_data_disk_attachment.data["cp-1/data"].lun == 3 &&
      azurerm_virtual_machine_data_disk_attachment.data["cp-1/data"].caching == "ReadOnly" &&
      azurerm_virtual_machine_data_disk_attachment.data["w-2/scratch"].lun == 1
    )
    error_message = "LUN follows slot and caching defaults to None"
  }

  assert {
    condition = jsonencode(output.disks) == jsonencode({
      cp-1 = [
        { key = "etcd", slot = 0, mount_path = "/var/lib/etcd", device = "/dev/disk/azure/scsi1/lun0" },
        { key = "data", slot = 3, mount_path = null, device = "/dev/disk/azure/scsi1/lun3" },
      ]
      w-1 = []
      w-2 = [{ key = "scratch", slot = 1, mount_path = "/scratch", device = "/dev/disk/azure/scsi1/lun1" }]
    })
    error_message = "Unexpected disks output: ${jsonencode(output.disks)}"
  }
}

run "vm_settings" {
  variables {
    os_disk_type       = "Premium_LRS"
    encryption_at_host = true
    boot_diagnostics   = true
    identity = {
      type         = "SystemAssigned, UserAssigned"
      identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id"]
    }
  }

  assert {
    condition     = azurerm_linux_virtual_machine.vm["cp-1"].os_disk[0].storage_account_type == "Premium_LRS"
    error_message = "os_disk_type sets the OS disk type"
  }

  assert {
    condition     = azurerm_linux_virtual_machine.vm["cp-1"].encryption_at_host_enabled == true
    error_message = "encryption_at_host is passed to the VM"
  }

  assert {
    condition     = length(azurerm_linux_virtual_machine.vm["cp-1"].boot_diagnostics) == 1
    error_message = "boot_diagnostics adds the block"
  }

  assert {
    condition     = azurerm_linux_virtual_machine.vm["cp-1"].identity[0].type == "SystemAssigned, UserAssigned" && length(azurerm_linux_virtual_machine.vm["cp-1"].identity[0].identity_ids) == 1
    error_message = "identity is passed to the VM"
  }
}

run "static_ip" {
  variables {
    subnet_cidrs = { a = "10.0.1.0/24" }
    vms = {
      cp-1 = { roles = ["control-plane"], instance_type = "Standard_D4s_v5", subnet = "a", private_ip = "10.0.1.10" }
    }
  }

  assert {
    condition = (
      azurerm_network_interface.vm["cp-1"].ip_configuration[0].private_ip_address_allocation == "Static" &&
      azurerm_network_interface.vm["cp-1"].ip_configuration[0].private_ip_address == "10.0.1.10"
    )
    error_message = "A fixed private_ip makes the NIC address static"
  }
}

run "static_ip_unknown_subnet_cidr" {
  variables {
    vms = {
      cp-1 = { roles = ["control-plane"], instance_type = "Standard_D4s_v5", subnet = "a", private_ip = "10.9.9.9" }
    }
  }

  assert {
    condition     = azurerm_network_interface.vm["cp-1"].ip_configuration[0].private_ip_address_allocation == "Static"
    error_message = "Without subnet_cidrs the address is not checked"
  }
}

run "static_ip_outside_subnet" {
  command = plan
  variables {
    subnet_cidrs = { a = "10.0.1.0/24" }
    vms = {
      cp-1 = { roles = ["control-plane"], instance_type = "Standard_D4s_v5", subnet = "a", private_ip = "10.0.2.10" }
    }
  }
  expect_failures = [azurerm_network_interface.vm]
}

run "bad_os_disk_type" {
  command = plan
  variables {
    os_disk_type = "UltraSSD_LRS"
  }
  expect_failures = [var.os_disk_type]
}

run "bad_identity_type" {
  command = plan
  variables {
    identity = { type = "Other" }
  }
  expect_failures = [var.identity]
}

run "user_assigned_without_ids" {
  command = plan
  variables {
    identity = { type = "UserAssigned" }
  }
  expect_failures = [var.identity]
}

run "group_bad_slot" {
  command = plan
  variables {
    data_disks = { a = { size_gb = 10, slot = 11 } }
  }
  expect_failures = [var.data_disks]
}

run "group_duplicate_slot" {
  command = plan
  variables {
    data_disks = { a = { size_gb = 10, slot = 1 }, b = { size_gb = 10, slot = 1 } }
  }
  expect_failures = [var.data_disks]
}

run "group_bad_key" {
  command = plan
  variables {
    data_disks = { Bad_Key = { size_gb = 10, slot = 1 } }
  }
  expect_failures = [var.data_disks]
}

run "group_relative_mount_path" {
  command = plan
  variables {
    data_disks = { a = { size_gb = 10, slot = 1, mount_path = "data" } }
  }
  expect_failures = [var.data_disks]
}

run "group_duplicate_mount_path" {
  command = plan
  variables {
    data_disks = { a = { size_gb = 10, slot = 1, mount_path = "/d" }, b = { size_gb = 10, slot = 2, mount_path = "/d" } }
  }
  expect_failures = [var.data_disks]
}

run "group_bad_type" {
  command = plan
  variables {
    data_disks = { a = { size_gb = 10, slot = 1, type = "UltraSSD_LRS" } }
  }
  expect_failures = [var.data_disks]
}

run "group_iops_rejected" {
  command = plan
  variables {
    data_disks = { a = { size_gb = 10, slot = 1, iops = 3000 } }
  }
  expect_failures = [var.data_disks]
}

run "group_throughput_rejected" {
  command = plan
  variables {
    data_disks = { a = { size_gb = 10, slot = 1, throughput = 125 } }
  }
  expect_failures = [var.data_disks]
}

run "group_bad_caching" {
  command = plan
  variables {
    data_disks = { a = { size_gb = 10, slot = 1, caching = "WriteOnly" } }
  }
  expect_failures = [var.data_disks]
}

run "vm_bad_slot" {
  command = plan
  variables {
    vms = { cp-1 = { instance_type = "Standard_D4s_v5", subnet = "a", data_disks = { a = { size_gb = 10, slot = -1 } } } }
  }
  expect_failures = [var.vms]
}

run "vm_duplicate_slot" {
  command = plan
  variables {
    vms = { cp-1 = { instance_type = "Standard_D4s_v5", subnet = "a", data_disks = { a = { size_gb = 10, slot = 2 }, b = { size_gb = 10, slot = 2 } } } }
  }
  expect_failures = [var.vms]
}

run "vm_bad_key" {
  command = plan
  variables {
    vms = { cp-1 = { instance_type = "Standard_D4s_v5", subnet = "a", data_disks = { "1a" = { size_gb = 10, slot = 1 } } } }
  }
  expect_failures = [var.vms]
}

run "vm_relative_mount_path" {
  command = plan
  variables {
    vms = { cp-1 = { instance_type = "Standard_D4s_v5", subnet = "a", data_disks = { a = { size_gb = 10, slot = 1, mount_path = "x/y" } } } }
  }
  expect_failures = [var.vms]
}

run "vm_duplicate_mount_path" {
  command = plan
  variables {
    vms = { cp-1 = { instance_type = "Standard_D4s_v5", subnet = "a", data_disks = { a = { size_gb = 10, slot = 1, mount_path = "/d" }, b = { size_gb = 10, slot = 2, mount_path = "/d" } } } }
  }
  expect_failures = [var.vms]
}

run "vm_bad_type" {
  command = plan
  variables {
    vms = { cp-1 = { instance_type = "Standard_D4s_v5", subnet = "a", data_disks = { a = { size_gb = 10, slot = 1, type = "PremiumV2_LRS" } } } }
  }
  expect_failures = [var.vms]
}

run "vm_iops_rejected" {
  command = plan
  variables {
    vms = { cp-1 = { instance_type = "Standard_D4s_v5", subnet = "a", data_disks = { a = { size_gb = 10, slot = 1, iops = 3000 } } } }
  }
  expect_failures = [var.vms]
}

run "vm_bad_caching" {
  command = plan
  variables {
    vms = { cp-1 = { instance_type = "Standard_D4s_v5", subnet = "a", data_disks = { a = { size_gb = 10, slot = 1, caching = "Always" } } } }
  }
  expect_failures = [var.vms]
}

run "group_bad_mount_path" {
  command = plan
  variables {
    data_disks = { a = { size_gb = 10, slot = 1, mount_path = "/var/my data" } }
  }
  expect_failures = [var.data_disks]
}

run "group_root_mount_path" {
  command = plan
  variables {
    data_disks = { a = { size_gb = 10, slot = 1, mount_path = "/" } }
  }
  expect_failures = [var.data_disks]
}

run "group_zero_size" {
  command = plan
  variables {
    data_disks = { a = { size_gb = 0, slot = 1 } }
  }
  expect_failures = [var.data_disks]
}

run "vm_bad_mount_path" {
  command = plan
  variables {
    vms = { cp-1 = { instance_type = "Standard_D4s_v5", subnet = "a", data_disks = { a = { size_gb = 10, slot = 1, mount_path = "/var/my data" } } } }
  }
  expect_failures = [var.vms]
}

run "vm_zero_size" {
  command = plan
  variables {
    vms = { cp-1 = { instance_type = "Standard_D4s_v5", subnet = "a", data_disks = { a = { size_gb = 0, slot = 1 } } } }
  }
  expect_failures = [var.vms]
}

run "ipv6_private_ip" {
  command = plan
  variables {
    vms = { cp-1 = { instance_type = "Standard_D4s_v5", subnet = "a", private_ip = "fd00::5" } }
  }
  expect_failures = [var.vms]
}

# Azure has no default tags in the provider: each resource sets them.
run "run_tags_reach_the_resources" {
  command = plan
  variables {
    run_tags = { qcm-run-id = "r-1", qcm-owner = "nightly", qcm-flow = "nightly", qcm-expires-at = "1797329400" }
  }
  assert {
    condition = alltrue([for r in concat(values(azurerm_linux_virtual_machine.vm), values(azurerm_network_interface.vm)) :
      r.tags["qcm-run-id"] == "r-1" && r.tags["qcm-expires-at"] == "1797329400"
    ])
    error_message = "VMs and network interfaces must carry the run tags"
  }
}
