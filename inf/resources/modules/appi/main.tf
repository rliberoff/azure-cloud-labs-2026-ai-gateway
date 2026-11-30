# Workspace-based Application Insights for the traces of API Management, the Foundry project and the A2A agent.
# Local authentication is disabled, so ingestion requires Microsoft Entra ID.
resource "azurerm_application_insights" "this" {
  name                         = var.name
  location                     = var.location
  resource_group_name          = var.resource_group_name
  workspace_id                 = var.log_analytics_workspace_id
  application_type             = "other"
  local_authentication_enabled = false
  tags                         = var.tags

  lifecycle {
    ignore_changes = [tags]
  }
}
