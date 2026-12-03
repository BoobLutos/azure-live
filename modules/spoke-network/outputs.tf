output "vnet_id" {
  description = "Spoke virtual network."
  value       = azurerm_virtual_network.spoke.id
}

output "subnet_ids" {
  description = "Subnet name => ID."
  value       = { for s in azurerm_virtual_network.spoke.subnet : s.name => s.id }
}
