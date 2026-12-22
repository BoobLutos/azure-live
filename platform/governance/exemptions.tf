# Policy exemptions: reviewed, time-limited exceptions to the guardrails.
#
# Owned by governance, not by the landing zones: a landing-zone team can't
# switch off a guardrail it is subject to. Each exemption is as narrow as
# Azure allows (one assignment, one scope, resource selectors by type), has an
# expiry date, and records why it exists. When expiresOn passes, Azure keeps the
# object for the record but stops honouring it. Decision 21.

locals {
  # No exemptions are active. Phase 3's "aks-dev-phase3" (dev subscription,
  # Deny-Costly-Resources, managedClusters and publicIPAddresses) was removed
  # on 2026-12-22 once the test cluster was gone. To repeat the AKS test, add
  # it back in a pull request, with a new expiry date:
  #
  #   "aks-dev-phase3" = {
  #     subscription = "lz_dev"
  #     assignment   = "Deny-Costly-Resources"
  #     expires_on   = "<YYYY-MM-DD>T23:59:59Z"
  #     resource_types = [
  #       "Microsoft.ContainerService/managedClusters",
  #       "Microsoft.Network/publicIPAddresses",
  #     ]
  #     display_name = "Phase 3: private dev AKS cluster and its egress IP"
  #     description  = "Allows the lz-dev-aks workspace to create one private, Free-tier AKS cluster and the public IP it uses for egress."
  #   }
  exemptions = {}
}

resource "azapi_resource" "exemption" {
  for_each = local.exemptions

  # 2022-07-01-preview is the API version that supports resourceSelectors on
  # exemptions.
  type      = "Microsoft.Authorization/policyExemptions@2022-07-01-preview"
  name      = each.key
  parent_id = "/subscriptions/${var.subscription_ids[each.value.subscription]}"

  body = {
    properties = {
      policyAssignmentId = "/providers/Microsoft.Management/managementGroups/alz/providers/Microsoft.Authorization/policyAssignments/${each.value.assignment}"
      exemptionCategory  = "Waiver"
      expiresOn          = each.value.expires_on
      displayName        = each.value.display_name
      description        = each.value.description
      metadata = {
        decision = "docs/decisions.md#21"
        owner    = "platform/governance"
      }
      resourceSelectors = [
        {
          name = "resource-types"
          selectors = [
            {
              kind = "resourceType"
              in   = each.value.resource_types
            }
          ]
        }
      ]
    }
  }

  # The assignments come from the alz module; wait for them.
  depends_on = [module.alz]
}
