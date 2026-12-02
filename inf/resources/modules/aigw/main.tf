locals {
  # Every Azure AI Gateway resource uses the generally available API version. azapi is required because azurerm has
  # no Azure AI Gateway resources; schema validation is disabled because the published azapi schema does not include
  # this API version yet. Bodies follow the ARM examples of the specification:
  # https://github.com/Azure/azure-rest-api-specs/tree/main/specification/apimanagement/resource-manager/Microsoft.ApiManagement/AIGateway
  api_version = "2026-11-01"

  # Built-in role definition ID. IDs are used instead of names because Azure roles are renamed from time to time.
  role_foundry_user = "53ca6127-db72-4b80-b1b0-d745d6d5456d"

  role_definition_id_prefix = "/subscriptions/${var.subscription_id}/providers/Microsoft.Authorization/roleDefinitions"

  # Every gateway has a single workspace, named default, that holds its models, aliases and tool servers.
  workspace_id = "${azapi_resource.gateway.id}/workspaces/default"
  hostname     = azapi_resource.gateway.output.hostname

  # The IP filter is added only when allowed ranges are configured, so the demo can switch it on and off.
  ip_filter_policies = length(var.allowed_caller_cidr_ranges) == 0 ? [] : [
    {
      type       = "ipFilter"
      action     = "Allow"
      cidrRanges = var.allowed_caller_cidr_ranges
    }
  ]
}

# Azure AI Gateway, the dedicated reception for model and MCP traffic. Its system-assigned identity calls Foundry.
resource "azapi_resource" "gateway" {
  type                      = "Microsoft.ApiManagement/aigateways@${local.api_version}"
  name                      = var.name
  parent_id                 = var.resource_group_id
  location                  = var.location
  schema_validation_enabled = false
  tags                      = var.tags

  identity {
    type = "SystemAssigned"
  }

  body = {
    sku = {
      name = "Standard"
    }
    properties = {
      publicNetworkAccess = "Enabled"
    }
  }

  response_export_values = {
    hostname = "properties.frontend.defaultHostname"
  }

  lifecycle {
    ignore_changes = [tags]
  }
}

# The gateway identity invokes the Foundry model deployments; callers never receive a Foundry credential.
resource "azurerm_role_assignment" "gateway_foundry_user" {
  scope              = var.foundry_account_id
  role_definition_id = "${local.role_definition_id_prefix}/${local.role_foundry_user}"
  principal_id       = azapi_resource.gateway.identity[0].principal_id
  principal_type     = "ServicePrincipal"
}

# Model provider for the Foundry account, authenticated with the gateway managed identity.
resource "azapi_resource" "foundry_provider" {
  type                      = "Microsoft.ApiManagement/aigateways/workspaces/modelProviders@${local.api_version}"
  name                      = "foundry"
  parent_id                 = local.workspace_id
  schema_validation_enabled = false

  body = {
    properties = {
      modelProviderType = "Foundry"
      displayName       = "Microsoft Foundry"
      foundry = {
        endpoint = {
          url = var.foundry_endpoint
        }
        resourceIds = [var.foundry_account_id]
      }
      authentication = {
        managedIdentity = {
          resource = "https://cognitiveservices.azure.com"
        }
      }
    }
  }

  depends_on = [azurerm_role_assignment.gateway_foundry_user]
}

# The Foundry deployment published in the gateway, with a token limit per caller identity.
resource "azapi_resource" "model" {
  type                      = "Microsoft.ApiManagement/aigateways/workspaces/modelProviders/models@${local.api_version}"
  name                      = var.model.deployment_name
  parent_id                 = azapi_resource.foundry_provider.id
  schema_validation_enabled = false

  body = {
    properties = {
      displayName = var.model.deployment_name
      deployment = {
        resourceId   = var.model.deployment_id
        modelName    = var.model.name
        modelVersion = var.model.version
      }
      supportedEndpoints = ["/openai/v1/chat/completions", "/openai/v1/responses"]
      policies = var.model_tokens_per_minute > 0 ? [
        {
          type       = "tokenLimit"
          count      = var.model_tokens_per_minute
          period     = "minute"
          counterKey = ["identity"]
        }
      ] : []
    }
  }
}

# Stable model name for applications: the model behind the alias can change without touching the application.
resource "azapi_resource" "model_alias" {
  type                      = "Microsoft.ApiManagement/aigateways/workspaces/aliases@${local.api_version}"
  name                      = var.model_alias
  parent_id                 = local.workspace_id
  schema_validation_enabled = false

  body = {
    properties = {
      aliasName      = var.model_alias
      description    = "Stable chat model name for the demo agents."
      selectionOrder = ["priority"]
      backendModels = [
        {
          resourceId = azapi_resource.model.id
          priority   = 0
          weight     = 1
        }
      ]
    }
  }

  response_export_values = {
    alias_name = "properties.aliasName"
  }
}

# Federated MCP server. The namespace prefixes every tool name, the allow list publishes only the approved tools,
# the request rate limit gives each caller identity its own allowance, and the optional IP filter restricts callers.
resource "azapi_resource" "tool_server" {
  type                      = "Microsoft.ApiManagement/aigateways/workspaces/toolServers@${local.api_version}"
  name                      = var.tool_server.name
  parent_id                 = local.workspace_id
  schema_validation_enabled = false

  body = {
    properties = {
      displayName    = var.tool_server.display_name
      description    = var.tool_server.description
      toolServerType = "mcp"
      allowList      = var.tool_server.allowed_tools
      endpoints = [
        for backend in var.tool_server.backends : {
          id        = backend.id
          namespace = backend.namespace
          kind      = "mcp"
          mcp = {
            endpoint = {
              url = backend.url
            }
            transport = "streamableHttp"
          }
          mode = backend.required ? "failClosed" : "failOpen"
        }
      ]
      policies = concat(
        var.tool_requests_per_minute > 0 ? [
          {
            type       = "requestRateLimit"
            count      = var.tool_requests_per_minute
            period     = "minute"
            counterKey = ["identity"]
          }
        ] : [],
        local.ip_filter_policies
      )
    }
  }
}
