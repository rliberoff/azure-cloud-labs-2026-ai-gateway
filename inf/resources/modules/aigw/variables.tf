variable "name" {
  description = "(Required) Name of the Azure AI Gateway, 3-24 lowercase letters, digits or hyphens."
  type        = string
  nullable    = false
}

variable "location" {
  description = "(Required) Azure region of the Azure AI Gateway."
  type        = string
  nullable    = false
}

variable "resource_group_id" {
  description = "(Required) Resource ID of the resource group that contains the Azure AI Gateway."
  type        = string
  nullable    = false
}

variable "subscription_id" {
  description = "(Required) Azure subscription ID, used to build built-in role definition IDs."
  type        = string
  nullable    = false
}

variable "foundry_account_id" {
  description = "(Required) Resource ID of the Foundry account published through the gateway."
  type        = string
  nullable    = false
}

variable "foundry_endpoint" {
  description = "(Required) Foundry endpoint of the account, without a trailing slash, for example https://<account>.services.ai.azure.com."
  type        = string
  nullable    = false
}

variable "model" {
  description = "(Required) Foundry model deployment published in the gateway: model name and version, deployment name and deployment resource ID."
  type = object({
    name            = string
    version         = string
    deployment_name = string
    deployment_id   = string
  })
  nullable = false
}

variable "model_tokens_per_minute" {
  description = "(Required) Tokens per minute that each caller identity may consume from the model."
  type        = number
  nullable    = false
}

variable "model_alias" {
  description = "(Required) Stable model name that applications send in the model field."
  type        = string
  nullable    = false
}

variable "tool_server" {
  description = "(Required) Federated MCP server: name, display name, description, published tool names after namespacing, and its MCP backends."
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
  nullable = false
}

variable "tool_requests_per_minute" {
  description = "(Required) Tool server requests per minute allowed to each caller identity."
  type        = number
  nullable    = false
}

variable "allowed_caller_cidr_ranges" {
  description = "(Required) CIDR ranges allowed to call the tool server. An empty list adds no IP filter."
  type        = list(string)
  nullable    = false
}

variable "tags" {
  description = "(Required) Tags assigned to the Azure AI Gateway."
  type        = map(string)
  nullable    = false
}
