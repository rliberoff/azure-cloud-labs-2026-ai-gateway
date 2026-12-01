# Changelog

All notable changes to this project are documented in this file. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- Terraform creates the Foundry project connection `learn-mcp-apim` with the full `APIM_MCP_URL` and key
  authentication through the `Ocp-Apim-Subscription-Key` header. An ephemeral `listSecrets` call reads the key of
  `learn-mcp-client` and writes it only to the write-only credentials of the connection, so it never reaches the
  Terraform state, `azd` or Git.
- Terraform creates the demo 1 prompt agent `learn-mcp-agent` on the Foundry project data plane with
  `azapi_data_plane_resource`. It uses the model deployment, the Microsoft Learn MCP tool through that connection
  without approval prompts, and the instructions in the `aif_agent` variable.
- New `FOUNDRY_AGENT_NAME` output, so `azd provision` stores the agent name in the environment.

### Changed

- The Foundry User role assignment of the deploying identity moved into the `aif` module, so the agent waits for
  it; a `moved` block keeps the existing assignment.
- The default `gpt-5-mini` deployment capacity rises from 10K to 500K tokens per minute, the whole default Tier 0
  quota per subscription and region, and the per-identity token limit of Azure AI Gateway rises from 10,000 to
  500,000 to match it.
- The session guide replaces the portal step that created the MCP tool, its connection and the agent with a check
  of the agent created by Terraform. `AGENTS.md` and the hints of `demo1_foundry_mcp.py` follow the same flow.
- Each demo in the session guide opens with what it explains and a table of what each step demonstrates.

### Fixed

- The `learn-mcp` API in API Management now forwards MCP requests to Microsoft Learn through the new
  `learn-mcp-backend` backend and `backendId`. With `serviceUrl` and `mcpProperties.endpoints`, API Management
  answered as its own MCP server and `tools/list` returned no tools.
- Foundry agent traces reach Application Insights. Both the account and the project Application Insights
  connections authenticate with `ProjectManagedIdentity` instead of a key, which Application Insights rejects with
  local authentication disabled, and both the account and the project identities get Monitoring Metrics Publisher
  on Application Insights. Traces only arrived once the account-level connection and identity were changed.
