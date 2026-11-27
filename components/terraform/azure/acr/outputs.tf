output "login_server" {
  description = "Login server of the registry, the prefix of its image names"
  value       = azurerm_container_registry.this.login_server
}

output "registry_id" {
  description = "Azure resource ID of the registry"
  value       = azurerm_container_registry.this.id
}
