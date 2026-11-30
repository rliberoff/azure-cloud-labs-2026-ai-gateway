output "name" {
  description = "Name of the Azure AI Gateway."
  value       = azapi_resource.gateway.name
}

output "workspace_id" {
  description = "Resource ID of the default workspace, the scope of the runtime role assignments."
  value       = local.workspace_id
}

output "model_base_url" {
  description = "Base URL of the OpenAI-compatible model endpoint of the default workspace, without a trailing slash."
  value       = "https://${local.hostname}/default/models/openai/v1"
}

output "model_alias" {
  description = "Callable alias returned by Azure AI Gateway for the OpenAI model field."
  value       = azapi_resource.model_alias.output.alias_name
}

output "mcp_url" {
  description = "Streamable HTTP endpoint of the federated MCP server."
  value       = "https://${local.hostname}/default/toolservers/${azapi_resource.tool_server.name}/mcp"
}
