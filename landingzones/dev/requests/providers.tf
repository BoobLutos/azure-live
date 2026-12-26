# Authentication: HCP Terraform dynamic credentials (OIDC). The plan phase signs
# in with the Reader identity, the apply phase with the dev apply identity.
# ARM_TENANT_ID and ARM_SUBSCRIPTION_ID (dev) come from HCP.
provider "azurerm" {
  features {
    resource_group {
      # A team may have put something into its resource group by hand; a
      # removal request must not delete that silently. The destroy fails
      # instead, and the platform team decides.
      prevent_deletion_if_contains_resources = true
    }
  }
  resource_provider_registrations = "none"
}
