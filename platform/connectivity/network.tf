# Hub network. Free-tier only: no firewall, gateway, Bastion, NAT gateway or
# public IP (blocked by Deny-Costly-Resources). Address space 10.10.0.0/22;
# the unused part is kept for a future firewall or gateway subnet.

locals {
  hub_tags = {
    env   = "platform"
    owner = "platform"
    phase = "1-landing-zone"
  }
}

resource "azurerm_resource_group" "network" {
  name     = module.conventions.hub_resource_group_name
  location = module.conventions.location
  tags     = local.hub_tags
}

# Inbound from the internet is already denied by the default rules; the
# explicit rule makes it visible and keeps it if someone adds allow rules.
resource "azurerm_network_security_group" "shared" {
  name                = "nsg-hub-shared-${module.conventions.location_short}"
  location            = azurerm_resource_group.network.location
  resource_group_name = azurerm_resource_group.network.name
  tags                = local.hub_tags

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

  depends_on = [module.baseline] # registers Microsoft.Network
}

# Subnets are declared inline so each one is created together with its NSG
# (Deny-Subnet-Without-Nsg would block a subnet created first and associated later).
resource "azurerm_virtual_network" "hub" {
  name                = module.conventions.hub_vnet_name
  location            = azurerm_resource_group.network.location
  resource_group_name = azurerm_resource_group.network.name
  address_space       = ["10.10.0.0/22"]
  tags                = local.hub_tags

  subnet {
    name             = "snet-shared"
    address_prefixes = ["10.10.0.0/24"]
    security_group   = azurerm_network_security_group.shared.id
  }
}

# Network Watcher lives where Azure itself would put it (NetworkWatcherRG,
# NetworkWatcher_<region>), because the Defender benchmark rule "Network
# Watcher should be enabled" looks only there. Azure can't create that group
# itself here: Require-RG-Tags blocks an untagged resource group.
resource "azurerm_resource_group" "network_watcher" {
  name     = "NetworkWatcherRG"
  location = module.conventions.location
  tags     = local.hub_tags
}

resource "azurerm_network_watcher" "this" {
  name                = "NetworkWatcher_${module.conventions.location}"
  location            = azurerm_resource_group.network_watcher.location
  resource_group_name = azurerm_resource_group.network_watcher.name
  tags                = local.hub_tags

  depends_on = [module.baseline]
}
