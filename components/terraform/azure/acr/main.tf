locals {
  name = coalesce(var.name, substr("${replace(lower(var.environment), "/[^a-z0-9]/", "")}acr", 0, 50))
}

resource "azurerm_container_registry" "this" {
  name                          = local.name
  resource_group_name           = var.resource_group_name
  location                      = var.region
  sku                           = var.sku
  admin_enabled                 = false
  public_network_access_enabled = var.public_network_access_enabled

  tags = local.cost_tags
}

resource "azurerm_role_assignment" "kubelet_pull" {
  count = var.kubelet_identity_object_id != null ? 1 : 0

  scope                = azurerm_container_registry.this.id
  role_definition_name = "AcrPull"
  principal_id         = var.kubelet_identity_object_id
}

resource "azurerm_role_assignment" "extra" {
  for_each = { for a in var.role_assignments : "${a.role_definition_name}/${a.principal_id}" => a }

  scope                = azurerm_container_registry.this.id
  role_definition_name = each.value.role_definition_name
  principal_id         = each.value.principal_id
}
