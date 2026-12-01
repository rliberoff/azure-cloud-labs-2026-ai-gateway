# azd stores these UPPER_CASE outputs as environment values. The demo scripts read them from the azd environment,
# and azd deploy reads AZURE_RESOURCE_GROUP and AZURE_CONTAINER_REGISTRY_ENDPOINT. No output carries a secret.

output "AZURE_RESOURCE_GROUP" {
  description = "Name of the resource group of the demo resources."
  value       = azurerm_resource_group.this.name
}

output "AZURE_CONTAINER_REGISTRY_ENDPOINT" {
  description = "Login server of the container registry where azd builds the A2A agent image."
  value       = module.cr.login_server
}

output "FOUNDRY_ACCOUNT_NAME" {
  description = "Name of the Foundry account that hosts the demo model and agent project."
  value       = module.aif.name
}

output "FOUNDRY_PROJECT_NAME" {
  description = "Name of the Foundry project that hosts the agent of demo 1."
  value       = module.aif.project_name
}

output "FOUNDRY_PROJECT_ENDPOINT" {
  description = "Endpoint of the Foundry project, used to invoke the agent of demo 1."
  value       = module.aif.project_endpoint
}

output "FOUNDRY_MODEL_DEPLOYMENT_NAME" {
  description = "Name of the chat model deployment."
  value       = module.aif.model_deployment_name
}

output "FOUNDRY_AGENT_NAME" {
  description = "Name of the Foundry agent of demo 1, created with its Microsoft Learn MCP tool behind API Management."
  value       = module.aif.agent_name
}

output "APIM_NAME" {
  description = "Name of the API Management instance."
  value       = module.apim.name
}

output "APIM_GATEWAY_URL" {
  description = "Gateway URL of the API Management instance."
  value       = module.apim.gateway_url
}

output "APIM_MCP_URL" {
  description = "Full MCP endpoint to register in Foundry or use with an API Management client."
  value       = module.apim.mcp_url
}

output "APIM_MCP_SUBSCRIPTION_ID" {
  description = "ID of the API-scoped MCP subscription; clients fetch its key at runtime."
  value       = module.apim.mcp_subscription_id
}

output "APIM_A2A_SUBSCRIPTION_ID" {
  description = "ID of the all-APIs subscription whose key the demo 3 client reads at run time."
  value       = module.apim.a2a_client_subscription_id
}

output "APIM_A2A_URL" {
  description = "Expected JSON-RPC endpoint after importing the A2A agent in API Management with the glosario-de-la-recepcion base path."
  value       = "${trimsuffix(module.apim.gateway_url, "/")}/glosario-de-la-recepcion"
}

output "APIM_A2A_AGENT_CARD_URL" {
  description = "Expected agent card endpoint after importing the A2A agent in API Management with the glosario-de-la-recepcion base path."
  value       = "${trimsuffix(module.apim.gateway_url, "/")}/glosario-de-la-recepcion/agent-card.json"
}

output "AI_GATEWAY_NAME" {
  description = "Name of the Azure AI Gateway."
  value       = module.aigw.name
}

output "AI_GATEWAY_MODEL_BASE_URL" {
  description = "Base URL of the OpenAI-compatible model endpoint of Azure AI Gateway."
  value       = module.aigw.model_base_url
}

output "AI_GATEWAY_MODEL_ALIAS" {
  description = "Model alias that the demo 2 agent sends in the model field."
  value       = module.aigw.model_alias
}

output "AI_GATEWAY_MCP_URL" {
  description = "Streamable HTTP endpoint of the federated MCP server of Azure AI Gateway."
  value       = module.aigw.mcp_url
}

output "AI_GATEWAY_MCP_ALLOWED_TOOLS" {
  description = "JSON list of the tool names that the federated MCP server publishes."
  value       = jsonencode(var.aigw_tool_server.allowed_tools)
}

output "A2A_AGENT_URL" {
  description = "Public URL of the A2A agent in Azure Container Apps: its JSON-RPC endpoint and the Runtime URL for API Management."
  value       = module.ca_a2a.url
}

output "A2A_AGENT_CARD_URL" {
  description = "URL of the agent card that API Management imports in demo 3."
  value       = "${module.ca_a2a.url}.well-known/agent-card.json"
}
