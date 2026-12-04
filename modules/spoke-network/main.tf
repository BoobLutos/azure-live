# A spoke network peered to the hub: resource group, one NSG per subnet, the
# virtual network with its subnets, a Network Watcher, and both peering links.
# Free-tier only; no gateways, so the peerings neither offer nor use one.

resource "azurerm_resource_group" "network" {
  name     = "rg-${var.name}-network-${var.location_short}"
  location = var.location
  tags     = var.tags
}

resource "azurerm_network_security_group" "subnet" {
  for_each = var.subnets

  name                = "nsg-${var.name}-${trimprefix(each.key, "snet-")}-${var.location_short}"
  location            = azurerm_resource_group.network.location
  resource_group_name = azurerm_resource_group.network.name
  tags                = var.tags

  # Explicit and visible; the default rules already deny internet inbound.
  security_rule {
    name                       = "Deny-Internet-Inbound"
    priority                   = 4096
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }
}

# Subnets inline, so each is created together with its NSG
# (Deny-Subnet-Without-Nsg would block a subnet created first and associated later).
resource "azurerm_virtual_network" "spoke" {
  name                = "vnet-${var.name}-${var.location_short}"
  location            = azurerm_resource_group.network.location
  resource_group_name = azurerm_resource_group.network.name
  address_space       = var.address_space
  tags                = var.tags

  dynamic "subnet" {
    for_each = var.subnets

    content {
      name             = subnet.key
      address_prefixes = [subnet.value]
      security_group   = azurerm_network_security_group.subnet[subnet.key].id
    }
  }
}

# Network Watcher lives where Azure itself would put it (NetworkWatcherRG,
# NetworkWatcher_<region>), because the Defender benchmark rule "Network
# Watcher should be enabled" looks only there. Azure can't create that group
# itself here: Require-RG-Tags blocks an untagged resource group.
resource "azurerm_resource_group" "network_watcher" {
  name     = "NetworkWatcherRG"
  location = var.location
  tags     = var.tags
}

resource "azurerm_network_watcher" "this" {
  name                = "NetworkWatcher_${var.location}"
  location            = azurerm_resource_group.network_watcher.location
  resource_group_name = azurerm_resource_group.network_watcher.name
  tags                = var.tags
}

# --- Peering (both directions) --------------------------------------------------
resource "azurerm_virtual_network_peering" "spoke_to_hub" {
  name                         = "peer-${var.name}-to-hub"
  resource_group_name          = azurerm_resource_group.network.name
  virtual_network_name         = azurerm_virtual_network.spoke.name
  remote_virtual_network_id    = var.hub_vnet_id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = false # no firewall/NVA in the hub yet
  allow_gateway_transit        = false
  use_remote_gateways          = false # the hub has no gateway (cost guardrail)
}

# Created in the connectivity subscription with the "Hub Peering Operator" role.
resource "azurerm_virtual_network_peering" "hub_to_spoke" {
  provider = azurerm.hub

  name                         = "peer-hub-to-${var.name}"
  resource_group_name          = var.hub_resource_group_name
  virtual_network_name         = var.hub_vnet_name
  remote_virtual_network_id    = azurerm_virtual_network.spoke.id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = false
  allow_gateway_transit        = false
  use_remote_gateways          = false
}
