mock_provider "azurerm" {
  mock_resource "azurerm_container_registry" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg/providers/Microsoft.ContainerRegistry/registries/tsacr" }
  }
}

variables {
  environment         = "t-s"
  region              = "northeurope"
  resource_group_name = "rg"
}

run "defaults" {
  assert {
    condition     = azurerm_container_registry.this.name == "tsacr" && !azurerm_container_registry.this.admin_enabled
    error_message = "The name comes from the environment and the admin user is off"
  }

  assert {
    condition     = length(azurerm_role_assignment.kubelet_pull) == 0 && length(azurerm_role_assignment.extra) == 0
    error_message = "No role assignment without principals"
  }
}

run "aks_pull" {
  variables {
    kubelet_identity_object_id = "00000000-0000-0000-0000-000000000002"
    role_assignments           = [{ principal_id = "00000000-0000-0000-0000-000000000003", role_definition_name = "AcrPush" }]
  }

  assert {
    condition     = azurerm_role_assignment.kubelet_pull[0].role_definition_name == "AcrPull" && length(azurerm_role_assignment.extra) == 1
    error_message = "The kubelet identity pulls and the extra assignment is made"
  }
}

run "bad_name" {
  command = plan

  variables {
    name = "has-dash"
  }

  expect_failures = [var.name]
}
