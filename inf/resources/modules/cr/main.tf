# Container registry for the A2A agent image. azd builds the image remotely in the registry, so the workstation
# needs no container runtime. The admin user stays disabled: every pull and push uses Microsoft Entra ID.
resource "azurerm_container_registry" "this" {
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "Basic"
  admin_enabled       = false
  tags                = var.tags

  lifecycle {
    ignore_changes = [tags]
  }
}
