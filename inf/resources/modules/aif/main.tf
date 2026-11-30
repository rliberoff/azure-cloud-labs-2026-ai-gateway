locals {
  # Built-in role definition IDs. IDs are used instead of names because Foundry roles were renamed recently.
  role_foundry_user                 = "53ca6127-db72-4b80-b1b0-d745d6d5456d"
  role_monitoring_metrics_publisher = "3913510d-42f4-4e42-8a64-420c390055eb"

  role_definition_id_prefix = "/subscriptions/${var.subscription_id}/providers/Microsoft.Authorization/roleDefinitions"

  # Host and path of the project data plane, the parent of the agents in the project.
  project_data_plane_id = "${azurerm_cognitive_account.this.custom_subdomain_name}.services.ai.azure.com/api/projects/${azurerm_cognitive_account_project.this.name}"

  learn_mcp_connection_name = "learn-mcp-apim"
  learn_mcp_server_label    = "microsoft_learn"
}

# Microsoft Foundry account (kind AIServices) with project management enabled.
# Local authentication is disabled: every caller, including the gateways and the A2A agent, uses Microsoft Entra ID.
resource "azurerm_cognitive_account" "this" {
  name                          = var.name
  location                      = var.location
  resource_group_name           = var.resource_group_name
  kind                          = "AIServices"
  sku_name                      = "S0"
  custom_subdomain_name         = var.name
  project_management_enabled    = true
  local_auth_enabled            = false
  public_network_access_enabled = true
  tags                          = var.tags

  identity {
    type = "SystemAssigned"
  }

  lifecycle {
    ignore_changes = [tags]
  }
}

# Foundry project that hosts the agent of demo 1 and its tracing view.
resource "azurerm_cognitive_account_project" "this" {
  name                 = var.project_name
  cognitive_account_id = azurerm_cognitive_account.this.id
  location             = var.location
  display_name         = var.project_display_name
  description          = var.project_description
  tags                 = var.tags

  identity {
    type = "SystemAssigned"
  }

  lifecycle {
    ignore_changes = [tags]
  }
}

# Chat model deployment used by the Foundry agent, Azure AI Gateway and the A2A agent. The deployment name equals
# the model name, so every client sends the same model ID.
resource "azurerm_cognitive_deployment" "this" {
  name                   = var.model.name
  cognitive_account_id   = azurerm_cognitive_account.this.id
  version_upgrade_option = "NoAutoUpgrade"

  model {
    format  = "OpenAI"
    name    = var.model.name
    version = var.model.version
  }

  sku {
    name     = var.model.sku
    capacity = var.model.capacity
  }
}

# Application Insights connections at account and project level, following the official Foundry template:
# https://github.com/microsoft-foundry/foundry-samples/blob/main/infrastructure/infrastructure-setup-bicep/01-connections/connection-application-insights.bicep
# azapi is used because azurerm has no project-level connection resource, and because sensitive_body is
# write-only: the connection string is sent to Azure but never stored in the Terraform state.
# Application Insights has local authentication disabled, so both connections authenticate with a managed identity
# instead of a key, with the connection string in metadata. Foundry Agent Service only sent server-side agent traces
# once the account-level connection used ProjectManagedIdentity and the account identity could publish to
# Application Insights; a key-based account connection silently drops them. The published schemas omit
# ProjectManagedIdentity, but ARM accepts it with this API version, so AzAPI schema validation is disabled.
# https://learn.microsoft.com/azure/foundry/observability/how-to/trace-ingestion-entra-authentication
resource "azapi_resource" "account_connection_appi" {
  type                      = "Microsoft.CognitiveServices/accounts/connections@2026-05-01"
  name                      = "${var.name}-appi"
  parent_id                 = azurerm_cognitive_account.this.id
  schema_validation_enabled = false

  body = {
    properties = {
      category      = "AppInsights"
      target        = var.application_insights_id
      authType      = "ProjectManagedIdentity"
      isSharedToAll = true
      metadata = {
        ApiType    = "Azure"
        ResourceId = var.application_insights_id
      }
    }
  }

  sensitive_body = {
    properties = {
      metadata = {
        ApplicationInsightsConnectionString = var.application_insights_connection_string
      }
    }
  }
}

# Foundry Agent Service publishes agent traces through the account-level connection with the account identity.
resource "azurerm_role_assignment" "account_appi_metrics_publisher" {
  scope              = var.application_insights_id
  role_definition_id = "${local.role_definition_id_prefix}/${local.role_monitoring_metrics_publisher}"
  principal_id       = azurerm_cognitive_account.this.identity[0].principal_id
  principal_type     = "ServicePrincipal"
}

# The project connection uses the same managed-identity authentication as the account connection.
resource "azapi_resource" "project_connection_appi" {
  type                      = "Microsoft.CognitiveServices/accounts/projects/connections@2026-05-01"
  name                      = "${var.project_name}-appi"
  parent_id                 = azurerm_cognitive_account_project.this.id
  schema_validation_enabled = false

  body = {
    properties = {
      category      = "AppInsights"
      target        = var.application_insights_id
      authType      = "ProjectManagedIdentity"
      isSharedToAll = true
      metadata = {
        ApiType    = "Azure"
        ResourceId = var.application_insights_id
      }
    }
  }

  sensitive_body = {
    properties = {
      metadata = {
        ApplicationInsightsConnectionString = var.application_insights_connection_string
      }
    }
  }
}

# The project identity also publishes to Application Insights, as the Foundry documentation for Entra-authenticated
# trace ingestion requires.
resource "azurerm_role_assignment" "project_appi_metrics_publisher" {
  scope              = var.application_insights_id
  role_definition_id = "${local.role_definition_id_prefix}/${local.role_monitoring_metrics_publisher}"
  principal_id       = azurerm_cognitive_account_project.this.identity[0].principal_id
  principal_type     = "ServicePrincipal"
}

# Demo 1: the presenter invokes the Foundry agent, and Terraform creates it on the project data plane with the same
# identity. Foundry User is required at account scope; a project-only assignment does not authorize agent and model
# calls.
resource "azurerm_role_assignment" "caller_foundry_user" {
  scope              = azurerm_cognitive_account.this.id
  role_definition_id = "${local.role_definition_id_prefix}/${local.role_foundry_user}"
  principal_id       = var.caller_object_id
}

# Remote MCP tool connection of demo 1: the full API Management route of Microsoft Learn with key authentication.
# Foundry sends the key in the Ocp-Apim-Subscription-Key header, and API Management strips it before forwarding.
# azapi is used because azurerm has no project-level connection resource. The key comes from an ephemeral value and
# goes into sensitive_body, which is write-only, so it never reaches the Terraform state. Without
# sensitive_body_version, the key is sent on every create and update of the connection. The RemoteTool category
# needs API version 2025-12-01 or later.
# https://learn.microsoft.com/azure/foundry/agents/how-to/mcp-authentication#key-based-authentication
resource "azapi_resource" "project_connection_learn_mcp" {
  type      = "Microsoft.CognitiveServices/accounts/projects/connections@2026-05-01"
  name      = local.learn_mcp_connection_name
  parent_id = azurerm_cognitive_account_project.this.id

  body = {
    properties = {
      category      = "RemoteTool"
      target        = var.learn_mcp_url
      authType      = "CustomKeys"
      isSharedToAll = true
    }
  }

  sensitive_body = {
    properties = {
      credentials = {
        keys = {
          "Ocp-Apim-Subscription-Key" = var.learn_mcp_subscription_key
        }
      }
    }
  }
}

# Prompt agent of demo 1 with the Microsoft Learn MCP tool behind API Management. Agents live on the Foundry project
# data plane, not in Azure Resource Manager, so azapi_data_plane_resource manages the named agent; each change of its
# definition creates a new agent version. The tool references the project connection, whose target prevails over
# server_url. The demo client approves tool calls itself, so the tool never asks for approval.
# https://learn.microsoft.com/azure/foundry/agents/how-to/deploy-hosted-agent-terraform
resource "azapi_data_plane_resource" "agent" {
  type      = "Microsoft.Foundry/agents@v1"
  name      = var.agent.name
  parent_id = local.project_data_plane_id

  body = {
    name = var.agent.name
    definition = {
      kind         = "prompt"
      model        = azurerm_cognitive_deployment.this.name
      instructions = var.agent.instructions
      tools = [
        {
          type                  = "mcp"
          server_label          = local.learn_mcp_server_label
          server_url            = var.learn_mcp_url
          project_connection_id = azapi_resource.project_connection_learn_mcp.name
          require_approval      = "never"
        }
      ]
    }
  }

  # A new Foundry User assignment can take several minutes to reach the data plane.
  retry = {
    error_message_regex = ["(?i)(permissiondenied|forbidden|unauthorized|\\b40[13]\\b)"]
  }

  # The deploying identity authorizes data-plane calls through this role; nothing in the body references it.
  depends_on = [azurerm_role_assignment.caller_foundry_user]
}
