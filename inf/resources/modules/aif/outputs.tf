output "id" {
  description = "Resource ID of the Foundry account."
  value       = azurerm_cognitive_account.this.id
}

output "name" {
  description = "Name of the Foundry account."
  value       = azurerm_cognitive_account.this.name
}

output "services_endpoint" {
  description = "Foundry endpoint of the account, without a trailing slash, as expected by an Azure AI Gateway model provider."
  value       = "https://${azurerm_cognitive_account.this.custom_subdomain_name}.services.ai.azure.com"
}

output "openai_v1_endpoint" {
  description = "Base URL of the OpenAI v1 API of the Foundry account, without a trailing slash."
  value       = "https://${azurerm_cognitive_account.this.custom_subdomain_name}.openai.azure.com/openai/v1"
}

output "project_endpoint" {
  description = "Endpoint of the Foundry project used by the Foundry SDK to invoke agents."
  value       = "https://${local.project_data_plane_id}"
}

output "agent_name" {
  description = "Name of the prompt agent of demo 1."
  value       = azapi_data_plane_resource.agent.name
}

output "project_name" {
  description = "Name of the Foundry project."
  value       = azurerm_cognitive_account_project.this.name
}

output "model_deployment_id" {
  description = "Resource ID of the chat model deployment."
  value       = azurerm_cognitive_deployment.this.id
}

output "model_deployment_name" {
  description = "Name of the chat model deployment."
  value       = azurerm_cognitive_deployment.this.name
}
