variable "name" {
  description = "(Required) Name of the API Management instance. It must be globally unique because it defines the gateway host name."
  type        = string
  nullable    = false
}

variable "location" {
  description = "(Required) Azure region of the API Management instance."
  type        = string
  nullable    = false
}

variable "resource_group_name" {
  description = "(Required) Name of the resource group that contains the API Management instance."
  type        = string
  nullable    = false
}

variable "subscription_id" {
  description = "(Required) Azure subscription ID, used to build built-in role definition IDs."
  type        = string
  nullable    = false
}

variable "publisher_name" {
  description = "(Required) Publisher name shown by API Management."
  type        = string
  nullable    = false
}

variable "publisher_email" {
  description = "(Required) Publisher email address of API Management."
  type        = string
  nullable    = false
}

variable "sku_name" {
  description = "(Required) API Management v2 SKU and capacity, for example BasicV2_1."
  type        = string
  nullable    = false
}

variable "log_analytics_workspace_id" {
  description = "(Required) Resource ID of the Log Analytics workspace that receives the resource logs."
  type        = string
  nullable    = false
}

variable "application_insights_id" {
  description = "(Required) Resource ID of the Application Insights component used by the gateway logger."
  type        = string
  nullable    = false
}

variable "application_insights_connection_string" {
  description = "(Required) Connection string of the Application Insights component used by the gateway logger."
  type        = string
  sensitive   = true
  nullable    = false
}

variable "tags" {
  description = "(Required) Tags assigned to the API Management instance."
  type        = map(string)
  nullable    = false
}
