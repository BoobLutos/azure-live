# Authentication: HCP Terraform dynamic credentials (OIDC). The plan phase signs
# in with the Reader identity, the apply phase with this workspace's apply
# identity. ARM_TENANT_ID and ARM_SUBSCRIPTION_ID (the spoke) come from HCP.
provider "azurerm" {
  features {}
  resource_provider_registrations = "none"
}

# Same identity, connectivity subscription: only to create the hub side of the
# peering ("Hub Peering Operator" role from bootstrap).
provider "azurerm" {
  alias = "hub"
  features {}
  subscription_id                 = var.subscription_ids["connectivity"]
  resource_provider_registrations = "none"
}
