package alz.guardrails_test

import rego.v1

import data.alz.guardrails

# --- helpers ------------------------------------------------------------------
good_tags := {"env": "dev", "owner": "platform", "phase": "1-landing-zone"}

plan_of(changes) := {"resource_changes": changes}

change(type, after) := {
	"address": sprintf("%s.test", [type]),
	"mode": "managed",
	"type": type,
	"change": {"actions": ["create"], "after": after},
}

compliant_rg := change("azurerm_resource_group", {"name": "rg-test", "location": "swedencentral", "tags": good_tags})

# --- baseline -------------------------------------------------------------------
test_compliant_resource_group_allowed if {
	count(guardrails.deny) == 0 with input as plan_of([compliant_rg])
}

test_hcp_wrapped_input_is_read if {
	firewall := change("azurerm_firewall", {"location": "swedencentral", "tags": good_tags})
	count(guardrails.deny) == 1 with input as {"plan": plan_of([firewall]), "run": {}}
}

test_deletes_are_ignored if {
	deleted := {
		"address": "azurerm_firewall.old",
		"mode": "managed",
		"type": "azurerm_firewall",
		"change": {"actions": ["delete"], "after": null},
	}
	count(guardrails.deny) == 0 with input as plan_of([deleted])
}

test_data_sources_are_ignored if {
	data_source := object.union(change("azurerm_firewall", {"location": "westeurope"}), {"mode": "data"})
	count(guardrails.deny) == 0 with input as plan_of([data_source])
}

# --- 1. forbidden types ----------------------------------------------------------
test_firewall_denied if {
	firewall := change("azurerm_firewall", {"location": "swedencentral", "tags": good_tags})
	count(guardrails.deny) == 1 with input as plan_of([firewall])
}

test_public_ip_denied if {
	pip := change("azurerm_public_ip", {"location": "swedencentral", "tags": good_tags})
	count(guardrails.deny) == 1 with input as plan_of([pip])
}

test_azapi_firewall_denied if {
	firewall := change("azapi_resource", {"type": "Microsoft.Network/azureFirewalls@2024-05-01", "location": "swedencentral"})
	count(guardrails.deny) == 1 with input as plan_of([firewall])
}

test_azapi_vnet_allowed if {
	vnet := change("azapi_resource", {"type": "Microsoft.Network/virtualNetworks@2024-05-01", "location": "swedencentral"})
	count(guardrails.deny) == 0 with input as plan_of([vnet])
}

# --- 2. region ---------------------------------------------------------------------
test_other_region_denied if {
	rg := change("azurerm_resource_group", {"name": "rg-test", "location": "westeurope", "tags": good_tags})
	count(guardrails.deny) == 1 with input as plan_of([rg])
}

test_region_display_name_allowed if {
	rg := change("azurerm_resource_group", {"name": "rg-test", "location": "Sweden Central", "tags": good_tags})
	count(guardrails.deny) == 0 with input as plan_of([rg])
}

test_global_location_allowed if {
	zone := change("azurerm_private_dns_zone", {"location": "global", "tags": good_tags})
	count(guardrails.deny) == 0 with input as plan_of([zone])
}

# --- 3. tags -----------------------------------------------------------------------
test_missing_tags_denied if {
	rg := change("azurerm_resource_group", {"name": "rg-test", "location": "swedencentral", "tags": {"env": "dev"}})
	count(guardrails.deny) == 1 with input as plan_of([rg])
}

test_null_tags_denied if {
	rg := change("azurerm_resource_group", {"name": "rg-test", "location": "swedencentral", "tags": null})
	count(guardrails.deny) == 1 with input as plan_of([rg])
}

test_untaggable_resource_allowed if {
	assignment := change("azurerm_role_assignment", {"scope": "/subscriptions/x", "role_definition_name": "Reader"})
	count(guardrails.deny) == 0 with input as plan_of([assignment])
}

# --- 4. Defender -------------------------------------------------------------------
test_defender_standard_denied if {
	pricing := change("azurerm_security_center_subscription_pricing", {"tier": "Standard", "resource_type": "VirtualMachines"})
	count(guardrails.deny) == 1 with input as plan_of([pricing])
}

test_defender_tier_missing_denied if {
	pricing := change("azurerm_security_center_subscription_pricing", {"resource_type": "VirtualMachines"})
	count(guardrails.deny) == 1 with input as plan_of([pricing])
}

test_defender_free_allowed if {
	pricing := change("azurerm_security_center_subscription_pricing", {"tier": "Free", "resource_type": "VirtualMachines"})
	count(guardrails.deny) == 0 with input as plan_of([pricing])
}

# --- 5. Log Analytics --------------------------------------------------------------
law(after) := change("azurerm_log_analytics_workspace", object.union({"location": "swedencentral", "tags": good_tags}, after))

test_law_capped_allowed if {
	count(guardrails.deny) == 0 with input as plan_of([law({"daily_quota_gb": 0.15, "retention_in_days": 30})])
}

test_law_unlimited_denied if {
	count(guardrails.deny) == 1 with input as plan_of([law({"daily_quota_gb": -1, "retention_in_days": 30})])
}

test_law_quota_missing_denied if {
	count(guardrails.deny) == 1 with input as plan_of([law({"retention_in_days": 30})])
}

test_law_quota_too_high_denied if {
	count(guardrails.deny) == 1 with input as plan_of([law({"daily_quota_gb": 1, "retention_in_days": 30})])
}

test_law_long_retention_denied if {
	count(guardrails.deny) == 1 with input as plan_of([law({"daily_quota_gb": 0.1, "retention_in_days": 90})])
}

# --- 6. AKS ---------------------------------------------------------------------
aks_good := {
	"location": "swedencentral",
	"tags": good_tags,
	"private_cluster_enabled": true,
	"sku_tier": "Free",
	"local_account_disabled": true,
	"default_node_pool": [{"vm_size": "Standard_D2ads_v5", "node_count": 1, "auto_scaling_enabled": false, "os_disk_type": "Ephemeral"}],
}

aks(overrides) := change("azurerm_kubernetes_cluster", object.union(aks_good, overrides))

test_aks_compliant_allowed if {
	count(guardrails.deny) == 0 with input as plan_of([aks({})])
}

test_aks_public_denied if {
	count(guardrails.deny) == 1 with input as plan_of([aks({"private_cluster_enabled": false})])
}

test_aks_standard_tier_denied if {
	count(guardrails.deny) == 1 with input as plan_of([aks({"sku_tier": "Standard"})])
}

test_aks_local_accounts_denied if {
	count(guardrails.deny) == 1 with input as plan_of([aks({"local_account_disabled": false})])
}

test_aks_large_vm_denied if {
	pool := [{"vm_size": "Standard_D8s_v5", "node_count": 1, "auto_scaling_enabled": false, "os_disk_type": "Ephemeral"}]
	count(guardrails.deny) == 1 with input as plan_of([aks({"default_node_pool": pool})])
}

test_aks_too_many_nodes_denied if {
	pool := [{"vm_size": "Standard_D2ads_v5", "node_count": 3, "auto_scaling_enabled": false, "os_disk_type": "Ephemeral"}]
	count(guardrails.deny) == 1 with input as plan_of([aks({"default_node_pool": pool})])
}

test_aks_autoscaling_max_checked if {
	pool := [{"vm_size": "Standard_D2ads_v5", "node_count": null, "auto_scaling_enabled": true, "min_count": 1, "max_count": 5, "os_disk_type": "Ephemeral"}]
	count(guardrails.deny) == 1 with input as plan_of([aks({"default_node_pool": pool})])
}

test_aks_autoscaling_within_limit_allowed if {
	pool := [{"vm_size": "Standard_D2ads_v5", "node_count": null, "auto_scaling_enabled": true, "min_count": 1, "max_count": 2, "os_disk_type": "Ephemeral"}]
	count(guardrails.deny) == 0 with input as plan_of([aks({"default_node_pool": pool})])
}

test_aks_extra_node_pool_denied if {
	pool := change("azurerm_kubernetes_cluster_node_pool", {"vm_size": "Standard_D2s_v5", "tags": good_tags})
	count(guardrails.deny) == 1 with input as plan_of([pool])
}

test_azapi_aks_denied if {
	cluster := change("azapi_resource", {"type": "Microsoft.ContainerService/managedClusters@2025-01-01", "location": "swedencentral"})
	count(guardrails.deny) == 1 with input as plan_of([cluster])
}

test_aks_egress_ip_allowed if {
	pip := change("azurerm_public_ip", {"location": "swedencentral", "tags": object.union(good_tags, {"purpose": "aks-egress"})})
	count(guardrails.deny) == 0 with input as plan_of([pip])
}

test_aks_managed_os_disk_denied if {
	pool := [{"vm_size": "Standard_D2ads_v5", "node_count": 1, "auto_scaling_enabled": false, "os_disk_type": "Managed"}]
	count(guardrails.deny) == 1 with input as plan_of([aks({"default_node_pool": pool})])
}

# --- 7. Self-service resource groups ---------------------------------------------
request_rg(tags) := change("azurerm_resource_group", {"location": "swedencentral", "tags": tags})

request_tags_good := {"env": "dev", "owner": "team-a", "phase": "self-service", "requested-by": "octocat", "expires-on": "2027-02-28", "request": "issue-42"}

test_request_rg_allowed if {
	count(guardrails.deny) == 0 with input as plan_of([request_rg(request_tags_good)])
}

test_request_rg_without_expiry_denied if {
	tags := object.remove(request_tags_good, ["expires-on"])
	count(guardrails.deny) == 1 with input as plan_of([request_rg(tags)])
}
