# Landing-zone guardrails (Phases 1-3), checked against every Terraform plan.
#
# One policy file with many rules, because the HCP Terraform free tier allows a
# single mandatory policy. The same file runs in two places:
#   - CI (opa test): unit tests in guardrails_test.rego
#   - HCP Terraform: the mandatory OPA policy on every workspace run
#     (query: data.alz.guardrails.deny)
#
# Azure Policy enforces the same intent inside Azure. This layer fails the plan
# before anything reaches Azure, with a clearer message.
package alz.guardrails

import rego.v1

# HCP passes {"plan": <plan JSON>, "run": ...}; opa/conftest get the plan JSON itself.
plan := object.get(input, "plan", input)

# Only resources being created or updated. Deletes are always allowed.
changes contains rc if {
	some rc in plan.resource_changes
	rc.mode == "managed"
	some action in rc.change.actions
	action in {"create", "update"}
}

# --- 1. Expensive resource types are blocked ----------------------------------
# Later phases remove entries here through a pull request. Public IPs and AKS
# clusters left this list in Phase 3; rule 6 allows them only in a narrow form.
forbidden_types := {
	"azurerm_firewall": "Azure Firewall",
	"azurerm_bastion_host": "Azure Bastion",
	"azurerm_virtual_network_gateway": "VPN/ExpressRoute gateway",
	"azurerm_express_route_circuit": "ExpressRoute circuit",
	"azurerm_network_ddos_protection_plan": "DDoS protection plan",
	"azurerm_application_gateway": "Application Gateway",
	"azurerm_nat_gateway": "NAT gateway",
	"azurerm_kubernetes_cluster_node_pool": "Extra AKS node pool (one system pool only)",
}

# The same, when created through azapi (type is "Provider/type@api-version").
# Public IPs and AKS clusters stay blocked here: they must go through azurerm,
# where rule 6 can check them.
forbidden_arm_types := {
	"microsoft.network/azurefirewalls",
	"microsoft.network/bastionhosts",
	"microsoft.network/virtualnetworkgateways",
	"microsoft.network/expressroutecircuits",
	"microsoft.network/ddosprotectionplans",
	"microsoft.network/applicationgateways",
	"microsoft.network/natgateways",
	"microsoft.network/publicipaddresses",
	"microsoft.containerservice/managedclusters",
}

deny contains msg if {
	some rc in changes
	label := forbidden_types[rc.type]
	msg := sprintf("%s: %s is blocked (cost guardrail).", [rc.address, label])
}

deny contains msg if {
	some rc in changes
	rc.type == "azapi_resource"
	arm_type := lower(split(rc.change.after.type, "@")[0])
	arm_type in forbidden_arm_types
	msg := sprintf("%s: %s is blocked through azapi (cost guardrail).", [rc.address, arm_type])
}

# --- 2. One region ------------------------------------------------------------
allowed_locations := {"swedencentral"}

deny contains msg if {
	some rc in changes
	location := rc.change.after.location
	is_string(location)
	normalized := lower(replace(location, " ", ""))
	normalized != "global"
	not normalized in allowed_locations
	msg := sprintf("%s: location %q is not allowed; use one of %v.", [rc.address, location, allowed_locations])
}

# --- 3. Required tags on every azurerm resource that supports tags ------------
required_tags := {"env", "owner", "phase"}

tags_of(after) := after.tags if {
	is_object(after.tags)
} else := {}

deny contains msg if {
	some rc in changes
	startswith(rc.type, "azurerm_")
	"tags" in object.keys(rc.change.after)
	present := {key | some key, _ in tags_of(rc.change.after)}
	missing := required_tags - present
	count(missing) > 0
	msg := sprintf("%s: missing required tags %v.", [rc.address, missing])
}

# --- 4. Defender for Cloud plans stay on the free tier ------------------------
deny contains msg if {
	some rc in changes
	rc.type == "azurerm_security_center_subscription_pricing"
	tier := object.get(rc.change.after, "tier", "unknown")
	tier != "Free"
	plan_name := object.get(rc.change.after, "resource_type", "unknown")
	msg := sprintf("%s: Defender plan %v must use tier \"Free\" (got %v).", [rc.address, plan_name, tier])
}

# --- 5. Log Analytics stays inside the free allowance -------------------------
max_daily_quota_gb := 0.15

max_retention_days := 30

deny contains msg if {
	some rc in changes
	rc.type == "azurerm_log_analytics_workspace"
	quota := object.get(rc.change.after, "daily_quota_gb", -1)
	not valid_quota(quota)
	msg := sprintf("%s: daily_quota_gb must be set, above 0 and at most %v (got %v).", [rc.address, max_daily_quota_gb, quota])
}

deny contains msg if {
	some rc in changes
	rc.type == "azurerm_log_analytics_workspace"
	retention := object.get(rc.change.after, "retention_in_days", 30)
	retention > max_retention_days
	msg := sprintf("%s: retention_in_days must be at most %v (got %v).", [rc.address, max_retention_days, retention])
}

valid_quota(quota) if {
	is_number(quota)
	quota > 0
	quota <= max_daily_quota_gb
}

# --- 6. AKS (Phase 3): one small, private, Free-tier cluster ------------------
# Azure Policy allows the types only through a time-limited exemption owned by
# governance (platform/governance/exemptions.tf). This layer limits the shape
# and size of what the exemption lets through. Decision 21.
aks_allowed_vm_sizes := {
	"Standard_D2s_v5",
	"Standard_D2as_v5",
	"Standard_D2ads_v5",
	"Standard_D2s_v6",
	"Standard_D2as_v6",
	"Standard_D2als_v6",
	"Standard_D2ads_v6",
}

aks_max_nodes := 2

aks_clusters contains rc if {
	some rc in changes
	rc.type == "azurerm_kubernetes_cluster"
}

deny contains msg if {
	some rc in aks_clusters
	object.get(rc.change.after, "private_cluster_enabled", false) != true
	msg := sprintf("%s: AKS clusters must be private (private_cluster_enabled = true).", [rc.address])
}

deny contains msg if {
	some rc in aks_clusters
	tier := object.get(rc.change.after, "sku_tier", "Free")
	tier != "Free"
	msg := sprintf("%s: AKS clusters must use the Free tier (got %v).", [rc.address, tier])
}

deny contains msg if {
	some rc in aks_clusters
	object.get(rc.change.after, "local_account_disabled", false) != true
	msg := sprintf("%s: AKS local accounts must be disabled; sign in with Entra ID (local_account_disabled = true).", [rc.address])
}

deny contains msg if {
	some rc in aks_clusters
	some pool in object.get(rc.change.after, "default_node_pool", [])
	size := object.get(pool, "vm_size", "unknown")
	not size in aks_allowed_vm_sizes
	msg := sprintf("%s: AKS node size %v is not allowed; use one of %v.", [rc.address, size, aks_allowed_vm_sizes])
}

deny contains msg if {
	some rc in aks_clusters
	some pool in object.get(rc.change.after, "default_node_pool", [])
	nodes := pool_max_nodes(pool)
	nodes > aks_max_nodes
	msg := sprintf("%s: AKS node pool may have at most %v nodes (got %v).", [rc.address, aks_max_nodes, nodes])
}

# Ephemeral OS disks only: no managed disk to pay for, and AKS's managed OS
# disks would be denied by Deny-ManagedDisk-Public-Network-Access anyway.
deny contains msg if {
	some rc in aks_clusters
	some pool in object.get(rc.change.after, "default_node_pool", [])
	disk := object.get(pool, "os_disk_type", "Managed")
	disk != "Ephemeral"
	msg := sprintf("%s: AKS node pools must use ephemeral OS disks (os_disk_type = \"Ephemeral\", got %v).", [rc.address, disk])
}

# Largest node count a pool can reach: max_count with autoscaling, else
# node_count. Unknown counts fail closed.
pool_max_nodes(pool) := n if {
	object.get(pool, "auto_scaling_enabled", false) == true
	n := object.get(pool, "max_count", null)
	is_number(n)
} else := n if {
	object.get(pool, "auto_scaling_enabled", false) != true
	n := object.get(pool, "node_count", null)
	is_number(n)
} else := 999

# Public IPs only for AKS egress, marked with the purpose tag.
deny contains msg if {
	some rc in changes
	rc.type == "azurerm_public_ip"
	object.get(tags_of(rc.change.after), "purpose", "") != "aks-egress"
	msg := sprintf("%s: public IPs are allowed only for AKS egress (tag purpose = \"aks-egress\").", [rc.address])
}

# --- 7. Self-service resource groups (decision 22) ------------------------------
# A resource group made from a request carries who asked and when it ends, so
# request-expiry can find it and costs can be traced to a person.
request_tags := {"requested-by", "expires-on", "request"}

deny contains msg if {
	some rc in changes
	rc.type == "azurerm_resource_group"
	object.get(tags_of(rc.change.after), "phase", "") == "self-service"
	some tag in request_tags
	not tags_of(rc.change.after)[tag]
	msg := sprintf("%s: self-service resource groups must carry the %v tag.", [rc.address, tag])
}
