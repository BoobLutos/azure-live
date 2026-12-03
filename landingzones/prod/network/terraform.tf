terraform {
  required_version = ">= 1.11"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.0, < 6.0"
    }
  }

  # No backend or cloud block: this folder is the working directory of a
  # VCS-less, API-driven HCP Terraform workspace (hcp-runs uploads it).
}
