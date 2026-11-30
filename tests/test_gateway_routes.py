import time
import unittest
from contextlib import redirect_stdout
from io import StringIO
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock, patch

import httpx
from azure.core.credentials import AccessToken

from demo import config, demo1_foundry_mcp, demo2_ai_gateway_mcp
from demo.mcp_http import McpReply


class GatewayRoutesTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.console = self.enterContext(redirect_stdout(StringIO()))
        self.settings = config.Settings({
            "AZURE_SUBSCRIPTION_ID": "lab-subscription",
            "AZURE_RESOURCE_GROUP": "rg-lab",
            "APIM_NAME": "apim-lab",
            "APIM_MCP_SUBSCRIPTION_ID": "learn-mcp-client",
            "APIM_MCP_URL": "https://apim.example/learn-mcp/mcp",
            "AI_GATEWAY_MCP_URL": "https://aigw.example/default/toolservers/learn/mcp",
            "AI_GATEWAY_MODEL_BASE_URL": "https://aigw.example/default/models/openai/v1",
            "AI_GATEWAY_MODEL_ALIAS": "chat",
            "FOUNDRY_AGENT_NAME": "learn-agent",
        })

    async def test_model_stays_on_ai_gateway_and_each_mcp_receives_only_its_credential(self):
        demo = demo2_ai_gateway_mcp
        self.enterContext(patch.object(demo, "load_settings", return_value=self.settings))
        identity = Mock(spec_set=["get_token"])
        identity.get_token.return_value = AccessToken("gateway-token", int(time.time()) + 3600)
        self.enterContext(patch.object(demo, "credential", return_value=identity))
        self.enterContext(patch.object(config, "credential", return_value=identity))
        management = self.enterContext(patch.object(config, "ApiManagementClient")).return_value.__enter__.return_value
        management.subscription.list_secrets.return_value.primary_key = "apim-key"
        model = self.enterContext(patch.object(demo, "OpenAIChatClient"))
        tools = self.enterContext(patch.object(demo, "MCPStreamableHTTPTool"))
        agent = self.enterContext(patch.object(demo, "Agent")).return_value.__aenter__.return_value
        agent.run = AsyncMock(return_value=SimpleNamespace(messages=[], text="MCP"))

        for gateway, url_key, headers in (
            ("ai-gateway", "AI_GATEWAY_MCP_URL", {"Authorization": "Bearer gateway-token"}),
            ("apim", "APIM_MCP_URL", {"Ocp-Apim-Subscription-Key": "apim-key"}),
        ):
            with self.subTest(gateway=gateway):
                await demo.ask("What is MCP?", gateway)
                self.assertEqual(tools.call_args.kwargs["url"], self.settings.output(url_key))
                self.assertEqual(tools.call_args.kwargs["static_headers"], headers)
                self.assertEqual(model.call_args.kwargs["base_url"], self.settings.output("AI_GATEWAY_MODEL_BASE_URL"))
                self.assertEqual(model.call_args.kwargs["model"], "chat")
                self.assertEqual(await model.call_args.kwargs["api_key"](), "gateway-token")

        management.subscription.list_secrets.assert_called_once_with("rg-lab", "apim-lab", "learn-mcp-client")
        requested_scopes = {call.args for call in identity.get_token.call_args_list}
        self.assertEqual(requested_scopes, {("https://ai.gateway.azure.com/.default",)})
        self.assertNotIn("apim-key", self.console.getvalue())
        self.assertNotIn("gateway-token", self.console.getvalue())

    def test_foundry_checks_the_effective_connection_and_full_path(self):
        demo = demo1_foundry_mcp
        self.enterContext(patch.object(demo, "load_settings", return_value=self.settings))
        project = self.enterContext(patch.object(demo, "_project")).return_value.__enter__.return_value
        definition = project.agents.get.return_value.versions.latest.definition
        proxy = self.settings.output("APIM_MCP_URL")
        upstream = "https://learn.microsoft.com/api/mcp"
        for inline, target, routed in (
            (proxy + "/", None, True),
            (upstream, None, False),
            ("https://apim.example/other/mcp", None, False),
            (None, None, False),
            (upstream, proxy, True),
            (proxy, upstream, False),
        ):
            with self.subTest(inline=inline, target=target):
                tool = SimpleNamespace(
                    type="mcp", server_label="learn", server_url=inline,
                    project_connection_id="/connections/learn" if target else None,
                )
                definition.tools = [tool]
                project.connections.get.return_value.target = target
                self.assertIs(demo.review(), routed)
        definition.tools = []
        self.assertFalse(demo.review())

    def test_catalog_does_not_report_success_when_the_gateway_denies_tools_list(self):
        demo = demo2_ai_gateway_mcp
        self.enterContext(patch.object(demo, "load_settings", return_value=self.settings))
        self.enterContext(patch.object(demo, "apim_subscription_headers", return_value={}))
        session = self.enterContext(patch.object(demo, "McpSession")).return_value.__enter__.return_value
        session.initialize.return_value = McpReply(200, httpx.Headers(), {"result": {}}, "")
        session.list_tools.return_value = McpReply(403, httpx.Headers(), None, "Forbidden")
        with self.assertRaisesRegex(SystemExit, "tools/list.*HTTP 403"):
            demo.list_tools("apim")
