terraform {
  required_version = ">= 1.11"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.0, < 6.0"
      # azurerm     -> the spoke's subscription
      # azurerm.hub -> the connectivity subscription (hub side of the peering)
      configuration_aliases = [azurerm.hub]
    }
  }
}
