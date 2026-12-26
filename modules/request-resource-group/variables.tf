variable "request" {
  description = "One request file from requests/<env>/, decoded."
  type = object({
    name         = string
    team         = string
    purpose      = string
    budget_sek   = number
    expires_on   = string
    requested_by = string
    issue        = number
  })
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "location_short" {
  description = "Short region code used in names."
  type        = string
}

variable "alert_email" {
  description = "Address that receives the budget alerts."
  type        = string
  sensitive   = true
}
