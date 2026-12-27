# One self-service resource group: created from a request file in requests/,
# which a GitHub issue form turned into a pull request. Decision 22.
#
# The checks below repeat what the form and its workflow already check, on
# purpose: a request file can also arrive by a hand-written pull request.

locals {
  name_ok    = can(regex("^[a-z][a-z0-9-]{1,22}[a-z0-9]$", var.request.name))
  team_ok    = can(regex("^[a-z][a-z0-9-]{1,30}$", var.request.team))
  budget_ok  = contains([10, 20, 50], var.request.budget_sek)
  expires_ok = can(regex("^\\d{4}-\\d{2}-\\d{2}$", var.request.expires_on)) && can(formatdate("YYYY", "${var.request.expires_on}T00:00:00Z"))

  # At most 90 days from the plan, so a request can't ask for a resource group
  # that lives for years. Expired requests are removed by request-expiry.
  # Terraform compares only numbers with <=, so dates go through timecmp; try()
  # turns an unparseable date into a failed check instead of an error.
  expiry_in_range = try(timecmp("${var.request.expires_on}T00:00:00Z", timeadd(plantimestamp(), "2160h")) <= 0, false)

  # First day of the current month (budgets can't start in the past).
  budget_start_date = formatdate("YYYY-MM-01'T'00:00:00'Z'", plantimestamp())

  tags = {
    env          = "dev"
    owner        = var.request.team
    phase        = "self-service"
    requested-by = var.request.requested_by
    expires-on   = var.request.expires_on
    request      = "issue-${var.request.issue}"
  }
}

resource "azurerm_resource_group" "this" {
  name     = "rg-req-${var.request.name}-${var.location_short}"
  location = var.location
  tags     = local.tags

  lifecycle {
    precondition {
      condition     = local.name_ok && local.team_ok
      error_message = "Request ${var.request.name}: name must match ^[a-z][a-z0-9-]{1,22}[a-z0-9]$ and team ^[a-z][a-z0-9-]{1,30}$."
    }
    precondition {
      condition     = local.budget_ok
      error_message = "Request ${var.request.name}: budget_sek must be 10, 20 or 50."
    }
    precondition {
      condition     = local.expires_ok && local.expiry_in_range
      error_message = "Request ${var.request.name}: expires_on must be a date (YYYY-MM-DD) at most 90 days ahead."
    }
  }
}

resource "azurerm_consumption_budget_resource_group" "this" {
  name              = "budget-req-${var.request.name}"
  resource_group_id = azurerm_resource_group.this.id
  amount            = var.request.budget_sek
  time_grain        = "Monthly"

  time_period {
    start_date = local.budget_start_date
  }

  notification {
    enabled        = true
    threshold      = 80
    threshold_type = "Actual"
    operator       = "GreaterThanOrEqualTo"
    contact_emails = [var.alert_email]
  }

  notification {
    enabled        = true
    threshold      = 100
    threshold_type = "Forecasted"
    operator       = "GreaterThanOrEqualTo"
    contact_emails = [var.alert_email]
  }

  lifecycle {
    ignore_changes = [time_period]
  }
}
