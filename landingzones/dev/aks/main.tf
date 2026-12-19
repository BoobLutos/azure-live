# lz-dev-aks: a private, Free-tier AKS cluster for Phase 3 testing, in its own
# state so that destroying it never touches the network or the baseline.
#
# Destroy when done: HCP Terraform -> lz-dev-aks -> Settings -> Destruction and
# Deletion -> Queue destroy plan. Cost while running: about 1.5 kr/hour (one
# D2ads_v5 node, the load balancer, the egress IP). Decision 21.

module "conventions" {
  source = "../../../modules/platform-conventions"

  management_subscription_id = var.subscription_ids["management"]
}

data "azurerm_client_config" "current" {}

locals {
  name = "aks-dev-${module.conventions.location_short}"
  tags = {
    env   = "dev"
    owner = "platform"
    phase = "3-aks"
  }
}

# The subnet reserved in Phase 1 (lz-dev-network); its NSG satisfies
# Deny-Subnet-Without-Nsg.
data "azurerm_subnet" "aks" {
  name                 = "snet-aks"
  virtual_network_name = "vnet-dev-${module.conventions.location_short}"
  resource_group_name  = "rg-dev-network-${module.conventions.location_short}"
}

resource "azurerm_resource_group" "aks" {
  name     = "rg-dev-aks-${module.conventions.location_short}"
  location = module.conventions.location
  tags     = local.tags
}

# --- Identity -------------------------------------------------------------------
# The control plane's own identity. It needs Network Contributor on the subnet
# (to place nodes and the API server's private endpoint) and on the egress IP.
# The dev apply identity may grant only roles from bootstrap's allow-list.
resource "azurerm_user_assigned_identity" "control_plane" {
  name                = "id-${local.name}"
  location            = azurerm_resource_group.aks.location
  resource_group_name = azurerm_resource_group.aks.name
  tags                = local.tags
}

resource "azurerm_role_assignment" "subnet" {
  scope                            = data.azurerm_subnet.aks.id
  role_definition_name             = "Network Contributor"
  principal_id                     = azurerm_user_assigned_identity.control_plane.principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "egress_ip" {
  scope                            = azurerm_public_ip.egress.id
  role_definition_name             = "Network Contributor"
  principal_id                     = azurerm_user_assigned_identity.control_plane.principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

# --- Egress ---------------------------------------------------------------------
# Nodes still need outbound internet (images, Flux pulling from GitHub). Our
# own IP, so it carries our tags and sits in our resource group; allowed by the
# governance exemption aks-dev-phase3 and by OPA only with purpose = aks-egress.
resource "azurerm_public_ip" "egress" {
  name                = "pip-${local.name}-egress"
  location            = azurerm_resource_group.aks.location
  resource_group_name = azurerm_resource_group.aks.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = merge(local.tags, { purpose = "aks-egress" })
}

# --- Cluster --------------------------------------------------------------------
resource "azurerm_kubernetes_cluster" "this" {
  name                = local.name
  location            = azurerm_resource_group.aks.location
  resource_group_name = azurerm_resource_group.aks.name
  node_resource_group = "rg-dev-aks-nodes-${module.conventions.location_short}"
  dns_prefix          = local.name
  sku_tier            = "Free"
  tags                = local.tags

  # Private API server: a private endpoint in snet-aks and a private DNS zone
  # managed by AKS. Required by Deny-Public-Endpoints (AKSDenyPaasPublicIP).
  private_cluster_enabled             = true
  private_cluster_public_fqdn_enabled = false

  # az aks command invoke: kubectl through Azure, no VPN or jump box needed.
  run_command_enabled = true

  # Entra ID sign-in and Azure RBAC for Kubernetes; no local admin account.
  local_account_disabled            = true
  role_based_access_control_enabled = true
  azure_active_directory_role_based_access_control {
    tenant_id          = data.azurerm_client_config.current.tenant_id
    azure_rbac_enabled = true
  }

  # Workload identity for later (pods signing in to Azure without secrets).
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  # Azure Policy add-on: enforces the ALZ pod-security policies inside the
  # cluster (Deny-Privileged-AKS, Deny-Priv-Esc-AKS, Enforce-AKS-HTTPS).
  azure_policy_enabled = true

  automatic_upgrade_channel = "patch"
  node_os_upgrade_channel   = "NodeImage"

  # Nodes come only from the default node pool below; node auto-provisioning
  # (Karpenter) stays off. Newer azurerm versions require the block.
  node_provisioning_profile {
    mode = "Manual"
  }

  default_node_pool {
    name                        = "system"
    vm_size                     = "Standard_D2ads_v5"
    node_count                  = 1
    auto_scaling_enabled        = false
    vnet_subnet_id              = data.azurerm_subnet.aks.id
    temporary_name_for_rotation = "systemtmp"

    # Ephemeral OS disk on the VM's 75 GiB temp disk: no managed disk to pay
    # for, and none for Deny-ManagedDisk-Public-Network-Access to block.
    os_disk_type    = "Ephemeral"
    os_disk_size_gb = 64
    tags            = local.tags

    upgrade_settings {
      max_surge = "1"
    }
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.control_plane.id]
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"

    # Pods and services get addresses outside every VNet range (10.0.0.0/8).
    pod_cidr          = "192.168.0.0/16"
    service_cidr      = "172.16.0.0/16"
    dns_service_ip    = "172.16.0.10"
    load_balancer_sku = "standard"
    outbound_type     = "loadBalancer"

    load_balancer_profile {
      outbound_ip_address_ids = [azurerm_public_ip.egress.id]
    }
  }

  depends_on = [
    azurerm_role_assignment.subnet,
    azurerm_role_assignment.egress_ip,
  ]
}

# People who may administer the cluster (kubectl through command invoke).
resource "azurerm_role_assignment" "cluster_admin" {
  for_each = toset(var.cluster_admin_object_ids)

  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = each.value
}

# --- Logs -----------------------------------------------------------------------
# Only who-did-what at admin level (kube-audit-admin) and Entra sign-ins
# (guard). kube-audit alone can be gigabytes a day; Container Insights stays
# off for the same reason. Decision 19.
resource "azurerm_monitor_diagnostic_setting" "aks" {
  name                       = "diag-aks-to-law"
  target_resource_id         = azurerm_kubernetes_cluster.this.id
  log_analytics_workspace_id = module.conventions.log_analytics_workspace_id

  enabled_log {
    category = "kube-audit-admin"
  }

  enabled_log {
    category = "guard"
  }
}

# --- GitOps ---------------------------------------------------------------------
# Flux runs inside the cluster and pulls apps/dev from GitHub. Nothing outside
# needs access to the private API server. Free on AKS.
resource "azurerm_kubernetes_cluster_extension" "flux" {
  name           = "flux"
  cluster_id     = azurerm_kubernetes_cluster.this.id
  extension_type = "microsoft.flux"
}

resource "azurerm_kubernetes_flux_configuration" "apps" {
  name       = "apps"
  cluster_id = azurerm_kubernetes_cluster.this.id
  namespace  = "flux-system"
  scope      = "cluster"

  git_repository {
    url                      = var.gitops_repository_url
    reference_type           = "branch"
    reference_value          = "main"
    sync_interval_in_seconds = 300
  }

  kustomizations {
    name                       = "apps"
    path                       = "./apps/dev"
    sync_interval_in_seconds   = 300
    garbage_collection_enabled = true
  }

  depends_on = [azurerm_kubernetes_cluster_extension.flux]
}
