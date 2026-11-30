output "id" {
  description = "Resource ID of the Container Apps environment."
  value       = azurerm_container_app_environment.this.id
}

output "default_domain" {
  description = "Default domain of the Container Apps environment, the suffix of every app host name."
  value       = azurerm_container_app_environment.this.default_domain
}
