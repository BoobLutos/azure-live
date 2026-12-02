output "baseline_resource_group_name" {
  description = "Baseline resource group in this subscription."
  value       = module.baseline.resource_group_name
}

output "hub_vnet_id" {
  description = "Hub virtual network. The spokes compute the same ID through modules/platform-conventions."
  value       = azurerm_virtual_network.hub.id
}

output "hub_vnet_id_matches_convention" {
  description = "Guards against drift between the real hub ID and the conventions module."
  value       = lower(azurerm_virtual_network.hub.id) == lower(module.conventions.hub_vnet_id)
}
