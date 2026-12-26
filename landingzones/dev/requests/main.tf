# lz-dev-requests: one resource group per request file in requests/dev/.
#
# Requests arrive as pull requests opened from the "Request a resource group"
# issue form (.github/workflows/requests.yml), or by hand. Each file is data
# only; the module decides what a request may create. Decision 22.

module "conventions" {
  source = "../../../modules/platform-conventions"

  management_subscription_id = var.subscription_ids["management"]
}

locals {
  request_dir = "${path.module}/../../../requests/dev"
  # File name (without .yaml) = request name; the module checks it matches.
  requests = {
    for f in fileset(local.request_dir, "*.yaml") :
    trimsuffix(f, ".yaml") => yamldecode(file("${local.request_dir}/${f}"))
  }
}

module "request" {
  source   = "../../../modules/request-resource-group"
  for_each = local.requests

  request        = each.value
  location       = module.conventions.location
  location_short = module.conventions.location_short
  alert_email    = var.alert_email
}

check "file_names_match" {
  assert {
    condition     = alltrue([for k, r in local.requests : k == r.name])
    error_message = "Every request file must be named <name>.yaml after its own name field."
  }
}
