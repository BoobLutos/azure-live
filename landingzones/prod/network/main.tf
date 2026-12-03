# lz-prod-network: the prod spoke, peered to the hub. No dev<->prod peering:
# the environments stay isolated from each other.

module "conventions" {
  source = "../../../modules/platform-conventions"

  management_subscription_id   = var.subscription_ids["management"]
  connectivity_subscription_id = var.subscription_ids["connectivity"]
}

module "spoke" {
  source = "../../../modules/spoke-network"

  providers = {
    azurerm     = azurerm
    azurerm.hub = azurerm.hub
  }

  name           = "prod"
  location       = module.conventions.location
  location_short = module.conventions.location_short
  address_space  = ["10.30.0.0/20"]
  subnets = {
    snet-workload = "10.30.0.0/24"
    snet-aks      = "10.30.4.0/22" # reserved for AKS in Phase 3; nothing deployed yet
  }

  hub_vnet_id             = module.conventions.hub_vnet_id
  hub_resource_group_name = module.conventions.hub_resource_group_name
  hub_vnet_name           = module.conventions.hub_vnet_name

  tags = {
    env   = "prod"
    owner = "platform"
    phase = "1-landing-zone"
  }
}
