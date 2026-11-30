locals {
  # Built-in role definition IDs. IDs are used instead of names because Azure roles are renamed from time to time.
  role_monitoring_metrics_publisher = "3913510d-42f4-4e42-8a64-420c390055eb"

  role_definition_id_prefix = "/subscriptions/${var.subscription_id}/providers/Microsoft.Authorization/roleDefinitions"

  learn_mcp_path   = "learn-mcp"
  mcp_message_path = "/mcp"
}

# API Management hosts the explicit Learn MCP route and the A2A API imported separately in the portal.
resource "azurerm_api_management" "this" {
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  publisher_name      = var.publisher_name
  publisher_email     = var.publisher_email
  sku_name            = var.sku_name
  tags                = var.tags

  identity {
    type = "SystemAssigned"
  }

  lifecycle {
    ignore_changes = [tags]
  }
}

# Backend of the Learn MCP proxy. The gateway appends the client path (/mcp) to this URL, so it stops at /api.
resource "azurerm_api_management_backend" "learn_mcp" {
  name                = "${local.learn_mcp_path}-backend"
  api_management_name = azurerm_api_management.this.name
  resource_group_name = var.resource_group_name
  protocol            = "http"
  url                 = "https://learn.microsoft.com/api"
  description         = "Public Microsoft Learn MCP server."
}

# AzureRM does not expose MCP APIs. The API only forwards MCP requests to Learn when it references a backend through
# backendId. With serviceUrl and mcpProperties.endpoints, as the published samples show, API Management answers as
# its own MCP server with no tools, and the service ignores transportType. AzAPI schema validation is disabled
# because the published schema does not describe this shape.
# https://learn.microsoft.com/azure/api-management/expose-existing-mcp-server
resource "azapi_resource" "learn_mcp" {
  type                      = "Microsoft.ApiManagement/service/apis@2025-09-01-preview"
  name                      = local.learn_mcp_path
  parent_id                 = azurerm_api_management.this.id
  schema_validation_enabled = false

  body = {
    properties = {
      type                 = "mcp"
      displayName          = "Microsoft Learn MCP"
      path                 = local.learn_mcp_path
      protocols            = ["https"]
      backendId            = azurerm_api_management_backend.learn_mcp.name
      subscriptionRequired = true
      mcpProperties = {
        transportType = "streamable"
      }
    }
  }
}

resource "azurerm_api_management_api_policy" "learn_mcp" {
  api_name            = azapi_resource.learn_mcp.name
  api_management_name = azurerm_api_management.this.name
  resource_group_name = var.resource_group_name
  xml_content         = <<-XML
    <policies>
      <inbound>
        <base />
        <set-header name="Ocp-Apim-Subscription-Key" exists-action="delete" />
        <set-query-parameter name="subscription-key" exists-action="delete" />
        <set-header name="Authorization" exists-action="delete" />
      </inbound>
      <backend><base /></backend>
      <outbound><base /></outbound>
      <on-error><base /></on-error>
    </policies>
  XML

  # Seed credential stripping once; keep the presenter's subsequent portal policy edits.
  lifecycle {
    ignore_changes = [xml_content]
  }
}

# ARM generates the keys; unlike an AzureRM subscription read, this resource does not call listSecrets.
resource "azapi_resource" "learn_mcp_client" {
  type                   = "Microsoft.ApiManagement/service/subscriptions@2024-05-01"
  name                   = "learn-mcp-client"
  parent_id              = azurerm_api_management.this.id
  response_export_values = []

  body = {
    properties = {
      displayName  = "Microsoft Learn MCP client"
      scope        = "/apis/${azapi_resource.learn_mcp.name}"
      state        = "active"
      allowTracing = false
    }
  }

  depends_on = [azurerm_api_management_api_policy.learn_mcp]
}

# Reads the primary key of learn-mcp-client for the Foundry project connection of demo 1. The action is ephemeral:
# it runs on every plan and apply, and its result is never written to the Terraform state or the plan.
ephemeral "azapi_resource_action" "learn_mcp_client_secrets" {
  type        = "Microsoft.ApiManagement/service/subscriptions@2024-05-01"
  resource_id = azapi_resource.learn_mcp_client.id
  action      = "listSecrets"
  method      = "POST"

  response_export_values = {
    primary_key = "primaryKey"
  }
}

# Application Insights has local authentication disabled, so the gateway publishes telemetry with its identity.
resource "azurerm_role_assignment" "apim_appi_metrics_publisher" {
  scope              = var.application_insights_id
  role_definition_id = "${local.role_definition_id_prefix}/${local.role_monitoring_metrics_publisher}"
  principal_id       = azurerm_api_management.this.identity[0].principal_id
  principal_type     = "ServicePrincipal"
}

# Resource logs and platform metrics of the instance go to resource-specific tables such as
# ApiManagementGatewayLogs. Azure keeps a diagnostic setting after its resource is deleted and reattaches it to a new
# resource with the same ID, so a recreated instance may already have it. azurerm would fail with "already exists";
# an idempotent PUT action creates or overwrites it instead.
resource "azapi_resource_action" "diagnostic_setting" {
  type        = "Microsoft.Insights/diagnosticSettings@2021-05-01-preview"
  resource_id = "${azurerm_api_management.this.id}/providers/Microsoft.Insights/diagnosticSettings/diag-${var.name}"
  method      = "PUT"

  body = {
    properties = {
      workspaceId                 = var.log_analytics_workspace_id
      logAnalyticsDestinationType = "Dedicated"
      logs = [
        {
          categoryGroup = "allLogs"
          enabled       = true
        }
      ]
      metrics = [
        {
          category = "AllMetrics"
          enabled  = true
        }
      ]
    }
  }
}

# Application Insights logger authenticated with the gateway identity.
resource "azurerm_api_management_logger" "appi" {
  name                = "appi"
  api_management_name = azurerm_api_management.this.name
  resource_group_name = var.resource_group_name
  resource_id         = var.application_insights_id
  buffered            = false

  application_insights {
    connection_string  = var.application_insights_connection_string
    identity_client_id = "SystemAssigned"
  }

  depends_on = [azurerm_role_assignment.apim_appi_metrics_publisher]
}

# Azure Monitor logger of the instance. azurerm cannot manage loggers of type azureMonitor, and the logger may
# already exist on the instance, so an idempotent PUT action is used instead of a managed resource.
resource "azapi_resource_action" "azure_monitor_logger" {
  type        = "Microsoft.ApiManagement/service/loggers@2024-06-01-preview"
  resource_id = "${azurerm_api_management.this.id}/loggers/azuremonitor"
  method      = "PUT"

  body = {
    properties = {
      loggerType = "azureMonitor"
      isBuffered = false
    }
  }
}

# Service-level diagnostics apply to the Learn MCP route and the A2A API imported in the portal. Payload bytes stay at 0: logging response
# bodies for all APIs would break MCP streaming, as the API Management MCP documentation warns, and the demo does
# not need request or response contents.
resource "azurerm_api_management_diagnostic" "appi" {
  identifier                = "applicationinsights"
  resource_group_name       = var.resource_group_name
  api_management_name       = azurerm_api_management.this.name
  api_management_logger_id  = azurerm_api_management_logger.appi.id
  sampling_percentage       = 100
  always_log_errors         = true
  log_client_ip             = false
  verbosity                 = "information"
  http_correlation_protocol = "W3C"

  frontend_request {
    body_bytes = 0
  }

  frontend_response {
    body_bytes = 0
  }

  backend_request {
    body_bytes = 0
  }

  backend_response {
    body_bytes = 0
  }
}

# API Management creates the azuremonitor diagnostic by itself once the diagnostic setting of the instance exists, so
# azurerm would fail with "already exists" even on a new instance. An idempotent PUT action overwrites it instead, and
# runs after the diagnostic setting so these values prevail over the defaults of the service.
resource "azapi_resource_action" "azure_monitor_diagnostic" {
  type        = "Microsoft.ApiManagement/service/diagnostics@2024-06-01-preview"
  resource_id = "${azurerm_api_management.this.id}/diagnostics/azuremonitor"
  method      = "PUT"

  body = {
    properties = {
      loggerId    = azapi_resource_action.azure_monitor_logger.resource_id
      alwaysLog   = "allErrors"
      logClientIp = false
      verbosity   = "information"
      sampling = {
        samplingType = "fixed"
        percentage   = 100
      }
      frontend = {
        request  = { body = { bytes = 0 } }
        response = { body = { bytes = 0 } }
      }
      backend = {
        request  = { body = { bytes = 0 } }
        response = { body = { bytes = 0 } }
      }
    }
  }

  depends_on = [azapi_resource_action.diagnostic_setting]
}

# Subscription with the all-APIs scope that the demo 3 client uses once the A2A API requires a subscription. The key
# is generated by API Management and read at run time through the management API, never exported.
resource "azurerm_api_management_subscription" "a2a_client" {
  subscription_id     = "a2a-client"
  display_name        = "Cliente A2A de la demo"
  resource_group_name = var.resource_group_name
  api_management_name = azurerm_api_management.this.name
  state               = "active"
  allow_tracing       = false
}
