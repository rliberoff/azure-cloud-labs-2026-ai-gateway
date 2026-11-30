variable "name" {
  description = "(Required) Name of the container app, 2-32 lowercase letters, digits or hyphens."
  type        = string
  nullable    = false
}

variable "resource_group_name" {
  description = "(Required) Name of the resource group that contains the container app."
  type        = string
  nullable    = false
}

variable "environment_id" {
  description = "(Required) Resource ID of the Container Apps environment."
  type        = string
  nullable    = false
}

variable "environment_default_domain" {
  description = "(Required) Default domain of the Container Apps environment."
  type        = string
  nullable    = false
}

variable "identity_id" {
  description = "(Required) Resource ID of the user-assigned identity of the app."
  type        = string
  nullable    = false
}

variable "identity_client_id" {
  description = "(Required) Client ID of the user-assigned identity, read by DefaultAzureCredential inside the container."
  type        = string
  nullable    = false
}

variable "container_registry_login_server" {
  description = "(Required) Login server of the container registry that holds the app image."
  type        = string
  nullable    = false
}

variable "azd_service_name" {
  description = "(Required) Name of the azd service in azure.yaml that deploys this app."
  type        = string
  nullable    = false
}

variable "foundry_openai_v1_endpoint" {
  description = "(Required) Base URL of the OpenAI v1 API of the Foundry account, without a trailing slash."
  type        = string
  nullable    = false
}

variable "model_deployment_name" {
  description = "(Required) Name of the Foundry model deployment the agent calls."
  type        = string
  nullable    = false
}

variable "tags" {
  description = "(Required) Tags assigned to the container app, merged with the azd-service-name tag."
  type        = map(string)
  nullable    = false
}
