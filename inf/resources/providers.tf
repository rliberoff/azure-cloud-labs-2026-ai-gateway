terraform {
  required_version = ">= 1.16.5"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.9.0"
    }

    # azapi covers what azurerm does not expose yet: Azure AI Gateway resources, the Azure Monitor logger of
    # API Management, project-level Foundry connections and the Foundry agent on the project data plane. An
    # ephemeral action reads the Learn MCP subscription key for the Foundry connection without storing it in the
    # state. It also writes the API Management diagnostic setting
    # and the azuremonitor diagnostic with idempotent PUTs, because Azure keeps the setting after its resource is
    # deleted and creates that diagnostic by itself.
    azapi = {
      source  = "azure/azapi"
      version = "~> 2.13.0"
    }

    # random generates the suffix of the globally unique resource names.
    random = {
      source  = "hashicorp/random"
      version = "~> 3.9.0"
    }
  }

  # Partial configuration: azd fills it from provider.conf.json with the outputs of the backend layer.
  backend "azurerm" {}
}

provider "azurerm" {
  features {
    api_management {
      # Demo environments are recreated often; a soft-deleted instance would block a new one with the same name.
      purge_soft_delete_on_destroy = true
      recover_soft_deleted         = false
    }

    app_configuration {
      purge_soft_delete_on_destroy = true
    }

    cognitive_account {
      # Soft-deleted Foundry accounts keep their custom subdomain reserved until purged.
      purge_soft_delete_on_destroy = true
    }

    key_vault {
      purge_soft_deleted_secrets_on_destroy = true
    }

    log_analytics_workspace {
      permanently_delete_on_destroy = true
    }

    resource_group {
      # Demo 1 and demo 3 add APIs to API Management from the Foundry portal and the Azure portal. They are not in
      # the Terraform state, so 'azd down resources' could not delete this dedicated demo resource group otherwise.
      prevent_deletion_if_contains_resources = false
    }
  }

  subscription_id = var.subscription_id
}

provider "azapi" {
  subscription_id = var.subscription_id
}
