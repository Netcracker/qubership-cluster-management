# A group of VMs (cluster nodes, Nexus or the jump host): each group is its own Atmos component and state.
# VNet traffic (Kubernetes, etcd, SSH from the jump host) passes the default NSG rules; Azure drops IPIP,
# so Calico must use VXLAN.
resource "azurerm_network_security_group" "main" {
  name                = "${var.environment}-${var.name}"
  location            = var.region
  resource_group_name = var.resource_group_name

  security_rule {
    name                       = "ports"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_ranges    = [for port in var.ports : tostring(port)]
    source_address_prefixes    = var.allowed_cidrs
    destination_address_prefix = "*"
  }

  tags = local.cost_tags
}

resource "azurerm_public_ip" "vm" {
  for_each = var.public ? var.vms : {}

  name                = "${var.environment}-${each.key}"
  location            = var.region
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"

  tags = local.cost_tags
}

resource "azurerm_network_interface" "vm" {
  for_each = var.vms

  name                = "${var.environment}-${each.key}"
  location            = var.region
  resource_group_name = var.resource_group_name

  ip_configuration {
    name                          = "main"
    subnet_id                     = var.subnet_ids[each.value.subnet]
    private_ip_address_allocation = each.value.private_ip == null ? "Dynamic" : "Static"
    private_ip_address            = each.value.private_ip
    public_ip_address_id          = var.public ? azurerm_public_ip.vm[each.key].id : null
  }

  tags = local.cost_tags

  lifecycle {
    precondition {
      condition = each.value.private_ip == null || lookup(var.subnet_cidrs, each.value.subnet, null) == null ? true : cidrcontains(
        coalesce(lookup(var.subnet_cidrs, each.value.subnet, null), "0.0.0.0/0"), coalesce(each.value.private_ip, "0.0.0.0")
      )
      error_message = "private_ip of the VM must be inside the CIDR block of its subnet."
    }
  }
}

resource "azurerm_network_interface_security_group_association" "vm" {
  for_each = var.vms

  network_interface_id      = azurerm_network_interface.vm[each.key].id
  network_security_group_id = azurerm_network_security_group.main.id
}

resource "azurerm_linux_virtual_machine" "vm" {
  for_each = var.vms

  name                  = "${var.environment}-${each.key}"
  location              = var.region
  resource_group_name   = var.resource_group_name
  size                  = each.value.instance_type
  admin_username        = "ubuntu"
  network_interface_ids = [azurerm_network_interface.vm[each.key].id]

  encryption_at_host_enabled = var.encryption_at_host ? true : null

  admin_ssh_key {
    username   = "ubuntu"
    public_key = var.ssh_public_key
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = coalesce(var.os_disk_type, "StandardSSD_LRS")
    disk_size_gb         = each.value.volume_size
  }

  dynamic "identity" {
    for_each = var.identity == null ? [] : [var.identity]
    content {
      type         = identity.value.type
      identity_ids = length(identity.value.identity_ids) == 0 ? null : identity.value.identity_ids
    }
  }

  dynamic "boot_diagnostics" {
    for_each = var.boot_diagnostics ? [1] : []
    content {}
  }

  source_image_reference {
    publisher = var.image.publisher
    offer     = var.image.offer
    sku       = var.image.sku
    version   = var.image.version
  }

  tags = merge(local.cost_tags, {
    Role = join(",", concat([var.name], each.value.roles))
  })
}

# Every VM of the group protected by the policy `backup_policy`. Destroy the VMs before the vault of azure/backup.
locals {
  backup = var.backup_policy != null ? var.backup_policies[var.backup_policy] : null
}

resource "azurerm_backup_protected_vm" "vm" {
  for_each = local.backup != null ? var.vms : {}

  resource_group_name = local.backup.resource_group_name
  recovery_vault_name = local.backup.vault_name
  backup_policy_id    = local.backup.policy_id
  source_vm_id        = azurerm_linux_virtual_machine.vm[each.key].id
}

# Data disks: a VM `data_disks` replaces the group `data_disks` (null inherits, {} means none). The disks are their
# own resources and never change the VM; the VM backup includes every attached disk.
locals {
  vm_data_disks = { for name, vm in var.vms : name => vm.data_disks != null ? vm.data_disks : var.data_disks }

  data_disks = {
    for d in flatten([
      for vm, disks in local.vm_data_disks : [for k, disk in disks : merge(disk, { vm = vm, key = k })]
    ]) : "${d.vm}/${d.key}" => d
  }
}

resource "azurerm_managed_disk" "data" {
  for_each = local.data_disks

  name                   = "${var.environment}-${each.value.vm}-${each.value.key}"
  location               = var.region
  resource_group_name    = var.resource_group_name
  storage_account_type   = coalesce(each.value.type, "StandardSSD_LRS")
  create_option          = "Empty"
  disk_size_gb           = each.value.size_gb
  disk_encryption_set_id = var.disk_encryption_set_id

  tags = local.cost_tags
}

resource "azurerm_virtual_machine_data_disk_attachment" "data" {
  for_each = local.data_disks

  managed_disk_id    = azurerm_managed_disk.data[each.key].id
  virtual_machine_id = azurerm_linux_virtual_machine.vm[each.value.vm].id
  lun                = each.value.slot
  caching            = coalesce(each.value.caching, "None")
}
