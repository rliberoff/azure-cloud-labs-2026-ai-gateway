variable "name" {
  description = "(Required) Name of the container registry, 5-50 lowercase letters or digits. It must be globally unique."
  type        = string
  nullable    = false
}

variable "location" {
  description = "(Required) Azure region of the container registry."
  type        = string
  nullable    = false
}

variable "resource_group_name" {
  description = "(Required) Name of the resource group that contains the container registry."
  type        = string
  nullable    = false
}

variable "tags" {
  description = "(Required) Tags assigned to the container registry."
  type        = map(string)
  nullable    = false
}
