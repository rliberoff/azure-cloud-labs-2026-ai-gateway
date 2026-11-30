output "id" {
  description = "Resource ID of the managed identity."
  value       = azurerm_user_assigned_identity.this.id
}

output "client_id" {
  description = "Client ID of the managed identity, used by DefaultAzureCredential inside the container."
  value       = azurerm_user_assigned_identity.this.client_id
}
