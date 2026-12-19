# Policy exemptions: reviewed, time-limited exceptions to the guardrails.
#
# Owned by governance, not by the landing zones: a landing-zone team can't
# switch off a guardrail it is subject to. Each exemption is as narrow as
# Azure allows (one assignment, one scope, resource selectors by type), has an
# expiry date, and records why it exists. When expiresOn passes, Azure keeps the
# object for the record but stops honouring it. Decision 21.

locals {
  # Phase 3: the private dev AKS cluster and its egress public IP are blocked
  # by Deny-Costly-Resources at alz. Extend the date in a pull request if the
  # testing period runs longer; remove the entry when Phase 3 is done.
  exemptions = {
    "aks-dev-phase3" = {
      subscription = "lz_dev"
      assignment   = "Deny-Costly-Resources"
      expires_on   = "2027-01-31T23:59:59Z"
      resource_types = [
        "Microsoft.ContainerService/managedClusters",
        "Microsoft.Network/publicIPAddresses",
      ]
      display_name = "Phase 3: private dev AKS cluster and its egress IP"
      description  = "Allows the lz-dev-aks workspace to create one private, Free-tier AKS cluster and the public IP it uses for egress. OPA limits the cluster's size; the nightly destroy workflow and the dev budget limit its cost."
    }
  }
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
