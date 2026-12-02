variable "environment_id" {
  description = "(Required) Unique developer environment ID, supplied by azd from AZURE_ENV_NAME. It must contain 2-10 lowercase letters or digits and is embedded in every resource name."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z0-9]{2,10}$", var.environment_id))
    error_message = "The environment_id must contain 2-10 lowercase letters or digits."
  }
}

variable "location" {
  description = "(Required) Azure region for every resource, supplied by azd from AZURE_LOCATION. It must support the selected Foundry model, API Management v2, Azure AI Gateway and Azure Container Apps; swedencentral supports all of them. See https://ai.gateway.azure.com/docs/regions-and-scaling."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.location))
    error_message = "The location must be an Azure region name in lowercase without spaces, for example swedencentral."
  }
}

variable "subscription_id" {
  description = "(Required) Azure subscription ID where the resources are created, supplied by azd from AZURE_SUBSCRIPTION_ID."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.subscription_id))
    error_message = "The subscription_id must be a GUID."
  }
}

variable "project_name" {
  description = "(Optional) Short project identifier used in resource names and in the project tag. Defaults to gaig (governed AI gateways)."
  type        = string
  default     = "gaig"
  nullable    = false

  validation {
    condition     = can(regex("^[a-z0-9]{2,4}$", var.project_name))
    error_message = "The project_name must contain 2-4 lowercase letters or digits."
  }
}

variable "tags" {
  description = "(Optional) Additional tags merged with the mandatory tags on every taggable resource."
  type        = map(string)
  default     = {}
  nullable    = false
}

variable "log_retention_in_days" {
  description = "(Optional) Retention in days of the Log Analytics workspace that stores gateway and container logs. Defaults to 30, the minimum billable retention."
  type        = number
  default     = 30
  nullable    = false

  validation {
    condition     = var.log_retention_in_days >= 30 && var.log_retention_in_days <= 730
    error_message = "The log_retention_in_days must be between 30 and 730."
  }
}

variable "aif_model" {
  description = "(Optional) Chat model deployed in the Foundry account. The deployment uses the model name, so clients send it as the model field. Defaults to gpt-5-mini 2025-08-07 with GlobalStandard and 500K tokens per minute, the whole default Tier 0 quota of the model per subscription and region. Check quota and model availability in the selected region."
  type = object({
    name     = string
    version  = string
    sku      = string
    capacity = number
  })
  default = {
    name     = "gpt-5-mini"
    version  = "2025-08-07"
    sku      = "GlobalStandard"
    capacity = 500
  }
  nullable = false

  validation {
    condition     = contains(["GlobalStandard", "DataZoneStandard", "Standard"], var.aif_model.sku)
    error_message = "The aif_model.sku must be GlobalStandard, DataZoneStandard or Standard."
  }

  validation {
    condition     = var.aif_model.capacity >= 1 && var.aif_model.capacity <= 1000
    error_message = "The aif_model.capacity, in thousands of tokens per minute, must be between 1 and 1000."
  }
}

variable "aif_agent" {
  description = "(Optional) Prompt agent of demo 1 that Terraform creates in the Foundry project with the Microsoft Learn MCP tool behind API Management. Defaults to learn-mcp-agent with Spanish instructions that always search Microsoft Learn first. The name starts and ends with a letter or digit and has at most 63 letters, digits or hyphens."
  type = object({
    name         = string
    instructions = string
  })
  default = {
    name         = "learn-mcp-agent"
    instructions = "Responde en español y busca siempre en Microsoft Learn antes de responder usando la herramienta `microsoft_learn`."
  }
  nullable = false

  validation {
    condition     = can(regex("^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$", var.aif_agent.name))
    error_message = "The aif_agent.name must contain 1-63 letters, digits or hyphens, and start and end with a letter or digit."
  }

  validation {
    condition     = length(trimspace(var.aif_agent.instructions)) > 0
    error_message = "The aif_agent.instructions must not be empty."
  }
}

variable "apim_publisher_email" {
  description = "(Required) Email address that API Management uses as publisher contact and for service notifications. Set it with 'azd env set APIM_PUBLISHER_EMAIL <email>'."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.apim_publisher_email))
    error_message = "The apim_publisher_email must be a valid email address."
  }
}

variable "apim_publisher_name" {
  description = "(Optional) Publisher name shown by API Management. Defaults to Azure Cloud Lab 2026."
  type        = string
  default     = "Azure Cloud Lab 2026"
  nullable    = false
}

variable "apim_sku_name" {
  description = "(Optional) API Management SKU and capacity. It must be a v2 tier, because the Foundry AI Gateway integration only accepts v2 instances and v2 tiers provision in minutes. Defaults to BasicV2_1. See https://learn.microsoft.com/azure/api-management/v2-service-tiers-overview."
  type        = string
  default     = "BasicV2_1"
  nullable    = false

  validation {
    condition     = can(regex("^(BasicV2|StandardV2|PremiumV2)_[1-9][0-9]?$", var.apim_sku_name))
    error_message = "The apim_sku_name must be a v2 tier with capacity, for example BasicV2_1 or StandardV2_1."
  }
}

variable "aigw_model_alias" {
  description = "(Optional) Stable model name that the demo 2 agent sends to Azure AI Gateway. Defaults to chat."
  type        = string
  default     = "chat"
  nullable    = false

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.aigw_model_alias))
    error_message = "The aigw_model_alias must contain 3-63 lowercase letters, digits, dots or hyphens, and start and end with a letter or digit."
  }
}

variable "aigw_model_tokens_per_minute" {
  description = "(Optional) Tokens per minute that each caller identity may consume from the model through Azure AI Gateway; 0 disables the gateway token limit policy. Defaults to 500000, the capacity of the default model deployment."
  type        = number
  default     = 0
  nullable    = false

  validation {
    condition     = var.aigw_model_tokens_per_minute >= 0
    error_message = "The aigw_model_tokens_per_minute must be zero or a positive number."
  }
}

variable "aigw_tool_server" {
  description = "(Optional) Federated MCP server of Azure AI Gateway. Tool names in allowed_tools include the namespace prefix, <namespace>_<tool>. Defaults to the read-only Microsoft Learn MCP server, publishing only its two search tools."
  type = object({
    name          = string
    display_name  = string
    description   = string
    allowed_tools = list(string)
    backends = list(object({
      id        = string
      namespace = string
      url       = string
      required  = bool
    }))
  })
  default = {
    name          = "learn"
    display_name  = "Microsoft Learn"
    description   = "Federated MCP server with the read-only search tools of Microsoft Learn."
    allowed_tools = ["learn_microsoft_docs_search", "learn_microsoft_code_sample_search"]
    backends = [
      {
        id        = "microsoft-learn"
        namespace = "learn"
        url       = "https://learn.microsoft.com/api/mcp"
        required  = true
      }
    ]
  }
  nullable = false

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.aigw_tool_server.name))
    error_message = "The aigw_tool_server.name must contain 3-63 lowercase letters, digits or hyphens, and start and end with a letter or digit."
  }

  validation {
    condition     = length(var.aigw_tool_server.backends) > 0 && alltrue([for backend in var.aigw_tool_server.backends : startswith(backend.url, "https://")])
    error_message = "The aigw_tool_server needs at least one backend, and every backend URL must use HTTPS."
  }
}

variable "aigw_tool_requests_per_minute" {
  description = "(Optional) Requests per minute that each caller identity may send to the federated MCP server. Defaults to 0, which disables the request rate limit policy. Set it with 'azd env set AIGW_TOOL_REQUESTS_PER_MINUTE <number>'."
  type        = number
  default     = 0
  nullable    = false

  validation {
    condition     = var.aigw_tool_requests_per_minute >= 0
    error_message = "The aigw_tool_requests_per_minute must be zero or a positive number."
  }
}

variable "aigw_allowed_caller_cidrs" {
  description = "(Optional) Comma-separated CIDR ranges allowed to call the federated MCP server. Empty, the default, adds no IP filter. Set it with 'azd env set AIGW_ALLOWED_CALLER_CIDRS <ranges>'; a range that excludes your own IP shows a 403."
  type        = string
  default     = ""
  nullable    = false

  validation {
    condition     = alltrue([for range in compact([for item in split(",", var.aigw_allowed_caller_cidrs) : trimspace(item)]) : can(cidrhost(range, 0))])
    error_message = "Every value in aigw_allowed_caller_cidrs must be a CIDR range, for example 203.0.113.0/24."
  }
}
