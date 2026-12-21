# plat-governance: management groups, Azure Policy and subscription placement
# under the existing intermediate root `alz` (created by bootstrap).
#
# Architecture and archetypes: lib/alz_lite.alz_architecture_definition.json
# and lib/*_lite.alz_archetype_definition.json.

locals {
  location = "swedencentral"

  # Upstream ALZ assignments started report-only (DoNotEnforce): they evaluate and
  # report compliance but block nothing. Remove a name from this map in a pull
  # request to start enforcing it. Our own guardrails (Enforce-Locations,
  # Enforce-RG-Locations, Deny-Costly-Resources, Require-RG-Tags) are not listed,
  # so they are enforced from day one.
  #
  # Phase 2 wave 1 (decision 18) enforced every assignment that flagged nothing
  # and doesn't depend on the AKS design. Phase 3 (decision 21) enforced the
  # corp denies and the AKS pod-security policies together with the private
  # cluster. Key Vault guardrails stay report-only until a vault exists.
  report_only = {
    platform     = ["Enforce-GR-KeyVault"]
    landingzones = ["Enforce-GR-KeyVault"]
  }

  # Parameters known only here. The library JSON carries placeholders.
  assignment_parameters = {
    # az aks command invoke runs its helper pod in the AKS-managed namespace
    # aks-command, and that pod allows privilege escalation, so Gatekeeper
    # blocked every command. The policy's default exclusions plus aks-command;
    # only people with the runcommand permission on the cluster can start
    # pods there. Decision 21.
    landingzones = {
      "Deny-Priv-Esc-AKS" = {
        parameters = {
          excludedNamespaces = jsonencode({
            value = ["kube-system", "gatekeeper-system", "azure-arc", "azure-extensions-usage-system", "aks-command"]
          })
        }
      }
    }
    alz = {
      "Deploy-Diag-Lite" = {
        parameters = {
          logAnalytics = jsonencode({ value = module.conventions.log_analytics_workspace_id })
        }
      }
    }
  }

  report_only_modifications = {
    for mg, assignments in local.report_only : mg => {
      for name in assignments : name => { enforcement_mode = "DoNotEnforce" }
    }
  }

  # Both maps merged per management group (a plain merge() would replace whole
  # management groups).
  policy_assignments_to_modify = {
    for mg in setunion(keys(local.report_only_modifications), keys(local.assignment_parameters)) : mg => {
      policy_assignments = merge(
        lookup(local.report_only_modifications, mg, {}),
        lookup(local.assignment_parameters, mg, {}),
      )
    }
  }

  # Subscription key (from the azure-alz-common variable set) => management group.
  placement = {
    management   = "management"
    connectivity = "connectivity"
    lz_dev       = "corp"
    lz_prod      = "corp"
    sandbox      = "sandbox"
  }
}

data "azapi_client_config" "current" {}

# Workspace ID computed from the subscription ID; known at plan time, which the
# alz provider needs.
module "conventions" {
  source = "../../modules/platform-conventions"

  management_subscription_id = var.subscription_ids["management"]
}

module "alz" {
  source  = "Azure/avm-ptn-alz/azurerm"
  version = "0.23.0"

  architecture_name  = "alz_lite"
  location           = local.location
  parent_resource_id = data.azapi_client_config.current.tenant_id # parent of the existing alz group
  enable_telemetry   = false

  policy_assignments_to_modify = local.policy_assignments_to_modify

  subscription_placement = {
    for key, mg in local.placement : key => {
      subscription_id       = var.subscription_ids[key]
      management_group_name = mg
    } if contains(keys(var.subscription_ids), key)
  }

  # If a placement is removed, move the subscription back to alz rather than
  # the tenant's default group, so it stays under governance.
  subscription_placement_destroy_behavior = "intermediate_root"
}
