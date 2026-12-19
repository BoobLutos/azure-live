output "cluster_name" {
  description = "AKS cluster name, for az aks command invoke."
  value       = azurerm_kubernetes_cluster.this.name
}

output "resource_group_name" {
  description = "Resource group of the cluster."
  value       = azurerm_resource_group.aks.name
}

output "egress_ip" {
  description = "Public IP the nodes use for outbound traffic."
  value       = azurerm_public_ip.egress.ip_address
}

output "oidc_issuer_url" {
  description = "OIDC issuer for workload identity."
  value       = azurerm_kubernetes_cluster.this.oidc_issuer_url
}
