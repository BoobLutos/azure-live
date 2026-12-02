# Single source of truth for names and IDs that more than one workspace needs.
# No resources: other workspaces compute IDs from here instead of reading
# another workspace's state.

terraform {
  required_version = ">= 1.11"
}

variable "management_subscription_id" {
  description = "Subscription ID of sub-platform-management-001."
  type        = string
}

variable "connectivity_subscription_id" {
  description = "Subscription ID of sub-platform-connectivity-001. Needed only for the hub network outputs."
  type        = string
  default     = null
}

locals {
  location       = "swedencentral"
  location_short = "swc"

  monitor_resource_group_name = "rg-mgmt-monitor-${local.location_short}"
  log_analytics_name          = "log-alz-mgmt-${local.location_short}"

  hub_resource_group_name = "rg-conn-network-${local.location_short}"
  hub_vnet_name           = "vnet-hub-${local.location_short}"
}

output "location" {
  description = "The one region the landing zone uses."
  value       = local.location
}

output "location_short" {
  description = "Short region code used in names."
  value       = local.location_short
}

output "monitor_resource_group_name" {
  description = "Resource group holding the central Log Analytics workspace."
  value       = local.monitor_resource_group_name
}

output "log_analytics_name" {
  description = "Name of the central Log Analytics workspace."
  value       = local.log_analytics_name
}

output "log_analytics_workspace_id" {
  description = "Resource ID of the central Log Analytics workspace."
  value       = "/subscriptions/${var.management_subscription_id}/resourceGroups/${local.monitor_resource_group_name}/providers/Microsoft.OperationalInsights/workspaces/${local.log_analytics_name}"
}

output "hub_resource_group_name" {
  description = "Resource group of the hub virtual network."
  value       = local.hub_resource_group_name
}

output "hub_vnet_name" {
  description = "Name of the hub virtual network."
  value       = local.hub_vnet_name
}

output "hub_vnet_id" {
  description = "Resource ID of the hub virtual network (null unless connectivity_subscription_id is set)."
  value       = var.connectivity_subscription_id == null ? null : "/subscriptions/${var.connectivity_subscription_id}/resourceGroups/${local.hub_resource_group_name}/providers/Microsoft.Network/virtualNetworks/${local.hub_vnet_name}"
}
