# --- Governance and security alerts (Phase 2) ----------------------------------
# Activity log alerts only: they are free, whereas metric alerts are billed per
# monitored series and log search alerts per rule. Each one emails the
# subscription's action group. Activity log alerts see subscription events only;
# management-group changes (policy assignments at alz) come through code and
# HCP Terraform, which is where their audit trail is. Decision 20.

# Every request Azure Policy blocks in this subscription, whoever made it: a
# portal click, the CLI or a Terraform apply.
resource "azurerm_monitor_activity_log_alert" "policy_deny" {
  name                = "alert-${var.name}-policy-deny"
  resource_group_name = azurerm_resource_group.baseline.name
  location            = "global"
  scopes              = ["/subscriptions/${var.subscription_id}"]
  description         = "A request was denied by Azure Policy in this subscription."
  tags                = var.tags

  criteria {
    category       = "Policy"
    operation_name = "Microsoft.Authorization/policies/deny/action"
  }

  action {
    action_group_id = azurerm_monitor_action_group.alerts.id
  }
}

# Access changes. GitOps creates very few role assignments, so each email
# should match a pull request; one that doesn't is worth a look.
resource "azurerm_monitor_activity_log_alert" "role_assignment" {
  name                = "alert-${var.name}-role-assignment"
  resource_group_name = azurerm_resource_group.baseline.name
  location            = "global"
  scopes              = ["/subscriptions/${var.subscription_id}"]
  description         = "A role assignment was created or deleted in this subscription."
  tags                = var.tags

  criteria {
    category      = "Administrative"
    resource_type = "Microsoft.Authorization/roleAssignments"
    statuses      = ["Succeeded"]
  }

  action {
    action_group_id = azurerm_monitor_action_group.alerts.id
  }
}

# Network security changes: NSGs (rules are inline here, so a rule change is an
# NSG write), standalone rules, route tables and routes. Terraform applies fire
# it too; a change without a matching HCP run was made outside GitOps, and the
# next drift check will also report it.
resource "azurerm_monitor_activity_log_alert" "network_security_change" {
  name                = "alert-${var.name}-network-security-change"
  resource_group_name = azurerm_resource_group.baseline.name
  location            = "global"
  scopes              = ["/subscriptions/${var.subscription_id}"]
  description         = "An NSG, NSG rule, route table or route was created, changed or deleted in this subscription."
  tags                = var.tags

  # Azure requires a subscription-scoped Administrative rule to have a filter
  # besides the category, and lists (anyOf conditions) don't count; the
  # single resource_provider does.
  criteria {
    category          = "Administrative"
    resource_provider = "Microsoft.Network"
    resource_types = [
      "Microsoft.Network/networkSecurityGroups",
      "Microsoft.Network/networkSecurityGroups/securityRules",
      "Microsoft.Network/routeTables",
      "Microsoft.Network/routeTables/routes",
    ]
    statuses = ["Succeeded"]
  }

  action {
    action_group_id = azurerm_monitor_action_group.alerts.id
  }
}
