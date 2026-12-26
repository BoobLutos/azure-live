output "requests" {
  description = "Resource group and expiry date per request."
  value = {
    for k, m in module.request : k => {
      resource_group = m.resource_group_name
      expires_on     = m.expires_on
    }
  }
}
