variable "name" {
  description = "Spoke name used in resource names, e.g. dev or prod."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{2,12}$", var.name))
    error_message = "name must be 2-12 lowercase letters or digits."
  }
}

variable "location" {
  description = "Region of the spoke."
  type        = string
  default     = "swedencentral"
}

variable "location_short" {
  description = "Short region code used in names."
  type        = string
  default     = "swc"
}

variable "address_space" {
  description = "Address space of the spoke virtual network. Must not overlap the hub or other spokes."
  type        = list(string)
}

variable "subnets" {
  description = "Subnet name => address prefix. Each subnet gets its own NSG."
  type        = map(string)
}

variable "hub_vnet_id" {
  description = "Resource ID of the hub virtual network (from modules/platform-conventions)."
  type        = string
}

variable "hub_resource_group_name" {
  description = "Resource group of the hub virtual network."
  type        = string
}

variable "hub_vnet_name" {
  description = "Name of the hub virtual network."
  type        = string
}

variable "tags" {
  description = "Tags for every taggable resource. Must include env, owner and phase."
  type        = map(string)

  validation {
    condition     = alltrue([for t in ["env", "owner", "phase"] : contains(keys(var.tags), t)])
    error_message = "tags must include env, owner and phase."
  }
}
