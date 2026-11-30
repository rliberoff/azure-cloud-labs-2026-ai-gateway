variable "name" {
  description = "(Required) Name of the user-assigned managed identity."
  type        = string
  nullable    = false
}

variable "location" {
  description = "(Required) Azure region of the managed identity."
  type        = string
  nullable    = false
}

variable "resource_group_name" {
  description = "(Required) Name of the resource group that contains the managed identity."
  type        = string
  nullable    = false
}

variable "subscription_id" {
  description = "(Required) Azure subscription ID, used to build built-in role definition IDs."
  type        = string
  nullable    = false
}

variable "container_registry_id" {
  description = "(Required) Resource ID of the container registry the identity pulls images from."
  type        = string
  nullable    = false
}

variable "foundry_account_id" {
  description = "(Required) Resource ID of the Foundry account whose model the identity invokes."
  type        = string
  nullable    = false
}

variable "tags" {
  description = "(Required) Tags assigned to the managed identity."
  type        = map(string)
  nullable    = false
}
