locals {
  # Built-in role definition IDs. IDs are used instead of names because Azure roles are renamed from time to time.
  role_acr_pull     = "7f951dda-4ed3-4680-a7ca-43fe172d538d"
  role_foundry_user = "53ca6127-db72-4b80-b1b0-d745d6d5456d"

  role_definition_id_prefix = "/subscriptions/${var.subscription_id}/providers/Microsoft.Authorization/roleDefinitions"
}

# User-assigned identity of the A2A agent. It exists before the container app, so the app can pull its image from the
# registry from its first revision.
resource "azurerm_user_assigned_identity" "this" {
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  lifecycle {
    ignore_changes = [tags]
  }
}

# The container app pulls the image that azd builds in the registry.
resource "azurerm_role_assignment" "acr_pull" {
  scope              = var.container_registry_id
  role_definition_id = "${local.role_definition_id_prefix}/${local.role_acr_pull}"
  principal_id       = azurerm_user_assigned_identity.this.principal_id
  principal_type     = "ServicePrincipal"
}

# The A2A agent calls the Foundry model deployment with Microsoft Entra ID.
resource "azurerm_role_assignment" "foundry_user" {
  scope              = var.foundry_account_id
  role_definition_id = "${local.role_definition_id_prefix}/${local.role_foundry_user}"
  principal_id       = azurerm_user_assigned_identity.this.principal_id
  principal_type     = "ServicePrincipal"
}
