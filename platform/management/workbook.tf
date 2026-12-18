# "Landing zone compliance" workbook: enforcement modes, non-compliance,
# policy denials and Deploy-Diag-Lite coverage on one page. Workbooks are
# free; the queries use Resource Graph and the free AzureActivity table.
# Decision 20.
resource "azurerm_application_insights_workbook" "compliance" {
  name                = uuidv5("url", "https://github.com/BoobLutos/azure-live/workbooks/landing-zone-compliance")
  resource_group_name = azurerm_resource_group.monitor.name
  location            = azurerm_resource_group.monitor.location
  display_name        = "Landing zone compliance"
  data_json = templatefile("${path.module}/workbooks/landing-zone-compliance.json", {
    workspace_id = azurerm_log_analytics_workspace.central.id
  })
  tags = local.platform_tags
}
