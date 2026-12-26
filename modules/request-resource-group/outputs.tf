output "resource_group_name" {
  description = "Name of the requested resource group."
  value       = azurerm_resource_group.this.name
}

output "expires_on" {
  description = "Date after which request-expiry proposes removal."
  value       = var.request.expires_on
}
