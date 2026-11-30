output "name" {
  description = "Name of the API Management instance."
  value       = azurerm_api_management.this.name
}

output "gateway_url" {
  description = "Gateway URL of the API Management instance, without a trailing slash."
  value       = azurerm_api_management.this.gateway_url
}

output "mcp_url" {
  description = "Streamable HTTP endpoint of the Microsoft Learn MCP proxy in API Management."
  value       = "${trimsuffix(azurerm_api_management.this.gateway_url, "/")}/${azapi_resource.learn_mcp.name}${local.mcp_message_path}"
}

output "mcp_subscription_id" {
  description = "ID of the subscription restricted to the Microsoft Learn MCP API, not its key."
  value       = azapi_resource.learn_mcp_client.name
}

output "mcp_subscription_primary_key" {
  description = "Primary key of the subscription restricted to the Microsoft Learn MCP API. It is ephemeral, so it only reaches write-only attributes and never the Terraform state."
  value       = ephemeral.azapi_resource_action.learn_mcp_client_secrets.output.primary_key
  ephemeral   = true
  sensitive   = true
}

output "a2a_client_subscription_id" {
  description = "ID of the all-APIs subscription used by the demo 3 client. The key itself is never exported."
  value       = azurerm_api_management_subscription.a2a_client.subscription_id
}
