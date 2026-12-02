mock_provider "azapi" {}
mock_provider "azurerm" {}

override_resource {
  target = azapi_resource.gateway
  values = {
    id     = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-lab/providers/Microsoft.ApiManagement/aigateways/aigw-lab"
    output = { hostname = "aigw-lab.ai.gateway.azure.com" }
  }
}

override_resource {
  target = azapi_resource.foundry_provider
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-lab/providers/Microsoft.ApiManagement/aigateways/aigw-lab/workspaces/default/modelProviders/foundry"
  }
}

override_resource {
  target = azapi_resource.model
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-lab/providers/Microsoft.ApiManagement/aigateways/aigw-lab/workspaces/default/modelProviders/foundry/models/gpt-5-mini"
  }
}

override_resource {
  target = azapi_resource.model_alias
  values = {
    output = { alias_name = "chat" }
  }
}

variables {
  name               = "aigw-lab"
  location           = "swedencentral"
  resource_group_id  = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-lab"
  subscription_id    = "00000000-0000-0000-0000-000000000001"
  foundry_account_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-lab/providers/Microsoft.CognitiveServices/accounts/foundry-lab"
  foundry_endpoint   = "https://foundry-lab.services.ai.azure.com"
  model = {
    name            = "gpt-5-mini"
    version         = "2025-08-07"
    deployment_name = "gpt-5-mini"
    deployment_id   = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-lab/providers/Microsoft.CognitiveServices/accounts/foundry-lab/deployments/gpt-5-mini"
  }
  model_alias = "chat"
  tool_server = {
    name          = "learn"
    display_name  = "Microsoft Learn"
    description   = "Microsoft Learn MCP"
    allowed_tools = ["learn_microsoft_docs_search"]
    backends = [{
      id        = "microsoft-learn"
      namespace = "learn"
      url       = "https://learn.microsoft.com/api/mcp"
      required  = true
    }]
  }
  model_tokens_per_minute    = 0
  tool_requests_per_minute   = 5
  allowed_caller_cidr_ranges = []
  tags                       = {}
}

run "zero_disables_token_limit" {
  command = plan

  variables {
    model_tokens_per_minute = 0
  }

  assert {
    condition     = length(azapi_resource.model.body.properties.policies) == 0
    error_message = "Zero must produce an empty model policy list."
  }
}

run "positive_enables_token_limit" {
  command = apply

  variables {
    model_tokens_per_minute = 500000
  }

  assert {
    condition = (
      length(azapi_resource.model.body.properties.policies) == 1 &&
      azapi_resource.model.body.properties.policies[0].type == "tokenLimit" &&
      azapi_resource.model.body.properties.policies[0].count == 500000 &&
      azapi_resource.model.body.properties.policies[0].period == "minute" &&
      azapi_resource.model.body.properties.policies[0].counterKey == ["identity"]
    )
    error_message = "A positive limit must produce the per-identity token limit policy."
  }
}

run "zero_removes_existing_token_limit" {
  command = plan

  variables {
    model_tokens_per_minute = 0
  }

  assert {
    condition     = length(azapi_resource.model.body.properties.policies) == 0
    error_message = "Changing the limit to zero must remove the existing policy."
  }
}

run "negative_token_limit_is_invalid" {
  command = plan

  variables {
    model_tokens_per_minute = -1
  }

  expect_failures = [var.model_tokens_per_minute]
}

run "zero_disables_tool_rate_limit" {
  command = plan

  variables {
    tool_requests_per_minute = 0
  }

  assert {
    condition     = length(azapi_resource.tool_server.body.properties.policies) == 0
    error_message = "Zero must produce an empty tool server policy list when no IP filter is configured."
  }
}

run "positive_enables_tool_rate_limit" {
  command = apply

  variables {
    tool_requests_per_minute   = 5
    allowed_caller_cidr_ranges = ["203.0.113.0/24"]
  }

  assert {
    condition = (
      length(azapi_resource.tool_server.body.properties.policies) == 2 &&
      azapi_resource.tool_server.body.properties.policies[0].type == "requestRateLimit" &&
      azapi_resource.tool_server.body.properties.policies[0].count == 5 &&
      azapi_resource.tool_server.body.properties.policies[0].period == "minute" &&
      azapi_resource.tool_server.body.properties.policies[0].counterKey == ["identity"] &&
      azapi_resource.tool_server.body.properties.policies[1].type == "ipFilter"
    )
    error_message = "A positive limit must produce the per-identity request policy alongside the IP filter."
  }
}

run "zero_removes_tool_rate_limit_and_keeps_ip_filter" {
  command = plan

  variables {
    tool_requests_per_minute   = 0
    allowed_caller_cidr_ranges = ["203.0.113.0/24"]
  }

  assert {
    condition = (
      length(azapi_resource.tool_server.body.properties.policies) == 1 &&
      azapi_resource.tool_server.body.properties.policies[0].type == "ipFilter" &&
      length(azapi_resource.tool_server.body.properties.policies[0].cidrRanges) == 1 &&
      azapi_resource.tool_server.body.properties.policies[0].cidrRanges[0] == "203.0.113.0/24"
    )
    error_message = "Zero must remove the request limit without removing the IP filter."
  }
}

run "negative_tool_rate_limit_is_invalid" {
  command = plan

  variables {
    tool_requests_per_minute = -1
  }

  expect_failures = [var.tool_requests_per_minute]
}
