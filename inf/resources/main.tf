data "azurerm_client_config" "current" {}

# Random suffix of every resource name. It is stored in the state, so it stays stable while the environment exists
# and changes after 'azd down'. A recreated environment therefore never collides with a resource group still being
# deleted, or with names that Azure is still releasing after a purge or keeps in soft delete. Only lowercase letters
# and digits, so the registry name is valid.
resource "random_string" "name_unique" {
  length  = 6
  lower   = true
  upper   = false
  numeric = true
  special = false
}

locals {
  name_unique = random_string.name_unique.result
  name_suffix = "${var.project_name}-${var.environment_id}-${local.name_unique}"

  name_resource_group = "rg-${local.name_suffix}"
  name_log            = "log-${local.name_suffix}"
  name_appi           = "appi-${local.name_suffix}"
  name_aif            = "aif-${local.name_suffix}"
  name_proj           = "proj-${local.name_suffix}"
  name_apim           = "apim-${local.name_suffix}"

  # Azure AI Gateway names have at most 24 characters, so the project name is left out.
  name_aigw   = "aigw-${var.environment_id}-${local.name_unique}"
  name_cr     = "cr${var.project_name}${var.environment_id}${local.name_unique}"
  name_id_a2a = "id-${local.name_suffix}-a2a"
  name_cae    = "cae-${local.name_suffix}"
  name_ca_a2a = "ca-${local.name_suffix}-a2a"

  # Name of the azd service in azure.yaml that builds and deploys the A2A agent.
  a2a_service_name = "a2a-agent"

  # Comma-separated CIDR ranges from the azd environment, as a list.
  aigw_allowed_caller_cidr_ranges = compact([for range in split(",", var.aigw_allowed_caller_cidrs) : trimspace(range)])

  # Built-in role definition IDs. IDs are used instead of names because Azure roles are renamed from time to time.
  role_ai_gateway_user = "caad7a21-134e-43f4-a550-c5ffc17e051c"

  role_definition_id_prefix = "/subscriptions/${var.subscription_id}/providers/Microsoft.Authorization/roleDefinitions"

  tags = merge(var.tags, {
    createdWith = "Terraform"
    createdAt   = "${formatdate("YYYY-MM-DD hh:mm:ss", timestamp())} UTC"
    project     = var.project_name
    environment = var.environment_id
    owner       = data.azurerm_client_config.current.object_id
  })
}

resource "azurerm_resource_group" "this" {
  name     = local.name_resource_group
  location = var.location
  tags     = local.tags

  lifecycle {
    ignore_changes = [tags]
  }
}

module "log" {
  source = "./modules/log"

  name                = local.name_log
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  retention_in_days   = var.log_retention_in_days
  tags                = local.tags
}

module "appi" {
  source = "./modules/appi"

  name                       = local.name_appi
  location                   = azurerm_resource_group.this.location
  resource_group_name        = azurerm_resource_group.this.name
  log_analytics_workspace_id = module.log.id
  tags                       = local.tags
}

# Demo 1: the Foundry project hosts the agent and its MCP tool connection to the Learn route of API Management.
module "aif" {
  source = "./modules/aif"

  subscription_id                        = var.subscription_id
  caller_object_id                       = data.azurerm_client_config.current.object_id
  learn_mcp_url                          = module.apim.mcp_url
  learn_mcp_subscription_key             = module.apim.mcp_subscription_primary_key
  agent                                  = var.aif_agent
  name                                   = local.name_aif
  location                               = azurerm_resource_group.this.location
  resource_group_name                    = azurerm_resource_group.this.name
  project_name                           = local.name_proj
  project_display_name                   = "Ni un agente sin pasar por Recepción"
  project_description                    = "Foundry agent with a Microsoft Learn MCP tool routed through API Management."
  model                                  = var.aif_model
  application_insights_id                = module.appi.id
  application_insights_connection_string = module.appi.connection_string
  tags                                   = local.tags
}

# The Foundry and local agents can use the Learn MCP proxy; demo 3 imports its A2A API in the portal.
module "apim" {
  source = "./modules/apim"

  name                                   = local.name_apim
  location                               = azurerm_resource_group.this.location
  resource_group_name                    = azurerm_resource_group.this.name
  subscription_id                        = var.subscription_id
  publisher_name                         = var.apim_publisher_name
  publisher_email                        = var.apim_publisher_email
  sku_name                               = var.apim_sku_name
  log_analytics_workspace_id             = module.log.id
  application_insights_id                = module.appi.id
  application_insights_connection_string = module.appi.connection_string
  tags                                   = local.tags
}

# Demo 2: Azure AI Gateway with the Foundry model behind an alias and a federated MCP server.
module "aigw" {
  source = "./modules/aigw"

  name               = local.name_aigw
  location           = azurerm_resource_group.this.location
  resource_group_id  = azurerm_resource_group.this.id
  subscription_id    = var.subscription_id
  foundry_account_id = module.aif.id
  foundry_endpoint   = module.aif.services_endpoint
  model = {
    name            = var.aif_model.name
    version         = var.aif_model.version
    deployment_name = module.aif.model_deployment_name
    deployment_id   = module.aif.model_deployment_id
  }
  model_tokens_per_minute    = var.aigw_model_tokens_per_minute
  model_alias                = var.aigw_model_alias
  tool_server                = var.aigw_tool_server
  tool_requests_per_minute   = var.aigw_tool_requests_per_minute
  allowed_caller_cidr_ranges = local.aigw_allowed_caller_cidr_ranges
  tags                       = local.tags
}

# Demo 3: the A2A agent runs in Azure Container Apps, and API Management reaches it over HTTPS.
module "cr" {
  source = "./modules/cr"

  name                = local.name_cr
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.tags
}

module "id_a2a" {
  source = "./modules/id"

  name                  = local.name_id_a2a
  location              = azurerm_resource_group.this.location
  resource_group_name   = azurerm_resource_group.this.name
  subscription_id       = var.subscription_id
  container_registry_id = module.cr.id
  foundry_account_id    = module.aif.id
  tags                  = local.tags
}

module "cae" {
  source = "./modules/cae"

  name                       = local.name_cae
  location                   = azurerm_resource_group.this.location
  resource_group_name        = azurerm_resource_group.this.name
  log_analytics_workspace_id = module.log.id
  tags                       = local.tags
}

module "ca_a2a" {
  source = "./modules/ca"

  name                            = local.name_ca_a2a
  resource_group_name             = azurerm_resource_group.this.name
  environment_id                  = module.cae.id
  environment_default_domain      = module.cae.default_domain
  identity_id                     = module.id_a2a.id
  identity_client_id              = module.id_a2a.client_id
  container_registry_login_server = module.cr.login_server
  azd_service_name                = local.a2a_service_name
  foundry_openai_v1_endpoint      = module.aif.openai_v1_endpoint
  model_deployment_name           = module.aif.model_deployment_name
  tags                            = local.tags

  # The identity needs its AcrPull role before the app references the registry.
  depends_on = [module.id_a2a]
}


# Demo 2 calls the gateway models and MCP servers with a Microsoft Entra token of the presenter, without gateway keys.
resource "azurerm_role_assignment" "caller_ai_gateway_user" {
  scope              = module.aigw.workspace_id
  role_definition_id = "${local.role_definition_id_prefix}/${local.role_ai_gateway_user}"
  principal_id       = data.azurerm_client_config.current.object_id
}
