output "vnet_id" {
  description = "Spoke virtual network."
  value       = module.spoke.vnet_id
}

output "subnet_ids" {
  description = "Subnet name => ID."
  value       = module.spoke.subnet_ids
}
