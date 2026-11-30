locals {
  # The app host name is the app name followed by the environment domain, so the agent card can announce its own
  # public URL from the first revision without a self-reference.
  public_url = "https://${var.name}.${var.environment_default_domain}/"

  # azd replaces this public bootstrap image with the A2A agent image on 'azd deploy'. Both listen on port 80.
  bootstrap_image = "mcr.microsoft.com/k8se/quickstart:latest"
}

# Container app of the A2A agent. azd finds it through the azd-service-name tag and deploys new revisions of the
# image, so the image is ignored after creation.
resource "azurerm_container_app" "this" {
  name                         = var.name
  container_app_environment_id = var.environment_id
  resource_group_name          = var.resource_group_name
  revision_mode                = "Single"
  tags                         = merge(var.tags, { "azd-service-name" = var.azd_service_name })

  identity {
    type         = "UserAssigned"
    identity_ids = [var.identity_id]
  }

  registry {
    server   = var.container_registry_login_server
    identity = var.identity_id
  }

  ingress {
    external_enabled = true
    target_port      = 80

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    # One warm replica keeps the first A2A call of the demo free of cold starts.
    min_replicas = 1
    max_replicas = 1

    container {
      name   = var.azd_service_name
      image  = local.bootstrap_image
      cpu    = 0.5
      memory = "1Gi"

      env {
        name  = "AZURE_CLIENT_ID"
        value = var.identity_client_id
      }

      env {
        name  = "FOUNDRY_OPENAI_V1_ENDPOINT"
        value = var.foundry_openai_v1_endpoint
      }

      env {
        name  = "FOUNDRY_MODEL_DEPLOYMENT_NAME"
        value = var.model_deployment_name
      }

      env {
        name  = "A2A_PUBLIC_URL"
        value = local.public_url
      }
    }
  }

  lifecycle {
    ignore_changes = [tags, template[0].container[0].image]
  }
}
