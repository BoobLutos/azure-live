# Authentication: HCP Terraform dynamic credentials (OIDC). The plan phase signs
# in with the Reader identity, the apply phase with the dev apply identity.
# ARM_TENANT_ID and ARM_SUBSCRIPTION_ID (dev) come from HCP.
#
# Only azurerm: everything here goes through Azure Resource Manager. HCP
# Terraform runs on the internet and can't reach the private API server, so
# there is no kubernetes or helm provider; workloads arrive through Flux.
provider "azurerm" {
  features {}
  resource_provider_registrations = "none"
}
