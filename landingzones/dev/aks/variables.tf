variable "subscription_ids" {
  description = "Subscription IDs by key (management, connectivity, lz_dev, lz_prod, sandbox). Set by the azure-alz-common variable set; never committed."
  type        = map(string)
}

variable "cluster_admin_object_ids" {
  description = "Entra object IDs (users or groups) that get Azure Kubernetes Service RBAC Cluster Admin on the cluster. Set as an HCL workspace variable in HCP, not committed."
  type        = list(string)
  default     = []
}

variable "gitops_repository_url" {
  description = "Public Git repository Flux pulls the workloads from."
  type        = string
  default     = "https://github.com/BoobLutos/azure-live"
}
