variable "name" {
  description = "(Required) Name of the Container Apps environment."
  type        = string
  nullable    = false
}

variable "location" {
  description = "(Required) Azure region of the Container Apps environment."
  type        = string
  nullable    = false
}

variable "resource_group_name" {
  description = "(Required) Name of the resource group that contains the Container Apps environment."
  type        = string
  nullable    = false
}

variable "log_analytics_workspace_id" {
  description = "(Required) Resource ID of the Log Analytics workspace that receives the container logs."
  type        = string
  nullable    = false
}

variable "tags" {
  description = "(Required) Tags assigned to the Container Apps environment."
  type        = map(string)
  nullable    = false
}
