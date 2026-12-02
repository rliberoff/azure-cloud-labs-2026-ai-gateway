import json
import time
import unittest
import warnings
from contextlib import redirect_stdout
from datetime import UTC, datetime
from io import StringIO
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock, patch

import httpx
import httpx2
from azure.core.credentials import AccessToken
from mcp import MCPDeprecationWarning
from openai import APITimeoutError, BadRequestError

from demo import config, demo1_foundry_mcp, demo2_ai_gateway_mcp, print_request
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
        http = self.enterContext(patch.object(demo.httpx2, "AsyncClient"))
        transport = self.enterContext(patch.object(demo, "streamable_http_client"))
        mcp = self.enterContext(patch.object(demo, "Client"))
        tools = self.enterContext(patch.object(demo, "MCPStreamableHTTPTool"))
        agent = self.enterContext(patch.object(demo, "Agent")).return_value.__aenter__.return_value
        agent.run = AsyncMock(return_value=SimpleNamespace(messages=[], text="MCP"))

        for gateway, url_key, headers in (
            ("ai-gateway", "AI_GATEWAY_MCP_URL", {"Authorization": "Bearer gateway-token"}),
            ("apim", "APIM_MCP_URL", {"Ocp-Apim-Subscription-Key": "apim-key"}),
        ):
            with self.subTest(gateway=gateway):
                await demo.ask("What is MCP?", gateway)
                self.assertEqual(http.call_args.kwargs["headers"], headers)
                self.assertEqual(http.call_args.kwargs["timeout"], 30)
                if gateway == "ai-gateway":
                    self.assertIsInstance(http.call_args.kwargs["transport"], demo.RateLimitRetryTransport)
                else:
                    self.assertIsNone(http.call_args.kwargs["transport"])
                transport.assert_called_with(
                    self.settings.output(url_key), http_client=http.return_value.__aenter__.return_value
                )
                mcp.assert_called_with(transport.return_value, mode="legacy", read_timeout_seconds=210)
                self.assertIs(tools.call_args.kwargs["mcp_client"], mcp.return_value.__aenter__.return_value)
                mcp.return_value.__aexit__.assert_awaited()
                http.return_value.__aexit__.assert_awaited()
                self.assertEqual(model.call_args.kwargs["base_url"], self.settings.output("AI_GATEWAY_MODEL_BASE_URL"))
                self.assertEqual(model.call_args.kwargs["model"], "chat")
                self.assertEqual(await model.call_args.kwargs["api_key"](), "gateway-token")

        management.subscription.list_secrets.assert_called_once_with("rg-lab", "apim-lab", "learn-mcp-client")
        requested_scopes = {call.args for call in identity.get_token.call_args_list}
        self.assertEqual(requested_scopes, {("https://ai.gateway.azure.com/.default",)})
        self.assertNotIn("apim-key", self.console.getvalue())
        self.assertNotIn("gateway-token", self.console.getvalue())

    async def test_rate_limit_retry_respects_delay_and_replays_read_only_requests(self):
        demo = demo2_ai_gateway_mcp
        requests = []

        def handle(request):
            requests.append(json.loads(request.content))
            if len(requests) == 1:
                return httpx2.Response(429, headers={"Retry-After": "10"})
            return httpx2.Response(200)

        transport = demo.RateLimitRetryTransport(httpx2.MockTransport(handle))
        with patch.object(demo.asyncio, "sleep", new_callable=AsyncMock) as sleep:
            async with httpx2.AsyncClient(transport=transport) as client:
                response = await client.post("https://aigw.example/mcp", json={"method": "ping"})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(requests, [{"method": "ping"}, {"method": "ping"}])
        sleep.assert_awaited_once_with(10)

    async def test_rate_limit_retry_is_bounded_and_does_not_repeat_unknown_tools(self):
        demo = demo2_ai_gateway_mcp
        for method, params, retry_after, expected in (
            ("tools/call", {"name": "learn_microsoft_docs_search"}, "1", 4),
            ("tools/call", {"name": "other_tool"}, "1", 1),
            ("ping", {}, "invalid", 1),
            ("ping", {}, "61", 1),
        ):
            with self.subTest(method=method, params=params, retry_after=retry_after):
                handler = Mock(side_effect=lambda request, delay=retry_after: httpx2.Response(
                    429, headers={"Retry-After": delay}
                ))
                transport = demo.RateLimitRetryTransport(httpx2.MockTransport(handler))
                with patch.object(demo.asyncio, "sleep", new_callable=AsyncMock) as sleep:
                    async with httpx2.AsyncClient(transport=transport) as client:
                        response = await client.post(
                            "https://aigw.example/mcp", json={"method": method, "params": params}
                        )
                self.assertEqual(response.status_code, 429)
                self.assertEqual(handler.call_count, expected)
                self.assertEqual(sleep.await_count, expected - 1)

    async def test_agent_suppresses_only_the_known_ping_warning(self):
        demo = demo2_ai_gateway_mcp
        self.enterContext(patch.object(demo, "load_settings", return_value=self.settings))
        self.enterContext(patch.object(demo, "_mcp_connection", return_value=("https://aigw.example/mcp", {})))
        self.enterContext(patch.object(demo, "credential"))
        self.enterContext(patch.object(demo, "OpenAIChatClient"))
        self.enterContext(patch.object(demo.httpx2, "AsyncClient"))
        self.enterContext(patch.object(demo, "streamable_http_client"))
        self.enterContext(patch.object(demo, "Client"))
        self.enterContext(patch.object(demo, "MCPStreamableHTTPTool"))
        agent = self.enterContext(patch.object(demo, "Agent")).return_value.__aenter__.return_value
        ping_warning = "ping is removed as of 2026-07-28; the method only works under mode='legacy'."

        async def run(question):
            warnings.warn_explicit(ping_warning, MCPDeprecationWarning, "_mcp.py", 683, module="agent_framework._mcp")
            warnings.warn_explicit(
                "Another MCP warning", MCPDeprecationWarning, "_mcp.py", 684, module="agent_framework._mcp"
            )
            warnings.warn_explicit(ping_warning, MCPDeprecationWarning, "other.py", 1, module="other")
            return SimpleNamespace(messages=[], text="MCP")

        agent.run = AsyncMock(side_effect=run)
        with warnings.catch_warnings(record=True) as captured:
            warnings.simplefilter("always")
            await demo.ask("What is MCP?")
            warnings.warn_explicit(ping_warning, MCPDeprecationWarning, "_mcp.py", 683, module="agent_framework._mcp")

        self.assertEqual(
            [str(warning.message) for warning in captured], ["Another MCP warning", ping_warning, ping_warning]
        )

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

    def test_request_time_uses_madrid_in_winter_and_summer(self):
        for month, expected in ((1, "2026-01-15 13:30:00 CET"), (7, "2026-07-15 14:30:00 CEST")):
            with self.subTest(month=month), patch("demo.datetime") as clock:
                instant = datetime(2026, month, 15, 12, 30, tzinfo=UTC)
                clock.now.side_effect = instant.astimezone
                print_request("MCP tools/list")
                self.assertIn(f"[{expected}] MCP tools/list\n", self.console.getvalue())

    def test_foundry_burst_reports_timeout_and_continues(self):
        demo = demo1_foundry_mcp
        self.enterContext(patch.object(demo, "load_settings", return_value=self.settings))
        self.enterContext(patch.object(demo, "_project"))
        timeout = APITimeoutError(request=httpx.Request("POST", "https://foundry.example"))

        with patch.object(demo, "_run", side_effect=[timeout, ([], "")]) as run:
            demo.burst_agent(2, "What is MCP?")

        self.assertEqual(run.call_count, 2)
        output = self.console.getvalue()
        self.assertRegex(output, r" CES?T\] \[01\] Pregunta a Foundry\n\[01\] Error de conexión con Foundry")
        self.assertIn("[01] Error de conexión con Foundry: Request timed out.", output)
        self.assertRegex(output, r" CES?T\] \[02\] Pregunta a Foundry\n\[02\] sin llamadas a herramientas")

    def test_foundry_burst_distinguishes_tool_errors_from_other_bad_requests(self):
        demo = demo1_foundry_mcp
        self.enterContext(patch.object(demo, "load_settings", return_value=self.settings))
        self.enterContext(patch.object(demo, "_project"))
        request = httpx.Request("POST", "https://foundry.example/responses")
        tool_error = BadRequestError(
            "Error code: 400 - A user error occurred while executing a tool call.",
            response=httpx.Response(400, request=request, headers={"x-request-id": "req-tool-01"}),
            body={"code": "tool_user_error", "message": "A user error occurred while executing a tool call."},
        )
        other_error = BadRequestError(
            "Unsupported input.", response=httpx.Response(400, request=request), body={"code": "invalid_input"},
        )
        with patch.object(demo, "_run", side_effect=[tool_error, other_error]):
            demo.burst_agent(2, "What is MCP?")

        rows = [line for line in self.console.getvalue().splitlines() if line.startswith(("[01]", "[02]"))]
        self.assertIn("Foundry HTTP 400 · tool_user_error · falló la llamada a la herramienta", rows[0])
        self.assertIn("request_id de Foundry: req-tool-01", rows[0])
        self.assertNotRegex(rows[0], "403|429")
        self.assertIn("Unsupported input.", rows[1])
        self.assertNotRegex(rows[1], "herramienta|request_id")

    def test_apim_burst_uses_one_session_and_prints_each_tool_response(self):
        demo = demo1_foundry_mcp
        self.enterContext(patch.object(demo, "load_settings", return_value=self.settings))
        self.enterContext(patch.object(demo, "_project", side_effect=AssertionError("Unexpected Foundry request")))
        management = self.enterContext(patch.object(config, "ApiManagementClient")).return_value.__enter__.return_value
        management.subscription.list_secrets.return_value.primary_key = "apim-key"
        methods = []
        statuses = [200, 200, 429, 200, 200, 429]
        responses = iter(statuses)

        def handle(request):
            self.assertEqual(str(request.url), self.settings.output("APIM_MCP_URL"))
            self.assertEqual(request.headers["Ocp-Apim-Subscription-Key"], "apim-key")
            payload = json.loads(request.content)
            methods.append(payload["method"])
            if payload["method"] == "initialize":
                return httpx.Response(200, headers={"Mcp-Session-Id": "learn-session"}, json={
                    "jsonrpc": "2.0", "id": payload["id"], "result": {"protocolVersion": "2025-11-25"},
                })
            self.assertEqual(request.headers["Mcp-Session-Id"], "learn-session")
            if payload["method"] == "notifications/initialized":
                return httpx.Response(202)
            self.assertEqual(payload["params"], {"name": "microsoft_docs_search", "arguments": {"query": "APIM"}})
            return httpx.Response(next(responses), json={"jsonrpc": "2.0", "id": payload["id"], "result": {}})

        client = httpx.Client
        transport = httpx.MockTransport(handle)
        with patch("demo.mcp_http.httpx.Client", side_effect=lambda **kwargs: client(transport=transport, **kwargs)):
            demo.burst(6, "APIM")

        management.subscription.list_secrets.assert_called_once_with("rg-lab", "apim-lab", "learn-mcp-client")
        self.assertEqual(methods, ["initialize", "notifications/initialized"] + ["tools/call"] * 6)
        output = self.console.getvalue()
        for attempt, status in enumerate(statuses, 1):
            self.assertIn(f"[{attempt:02d}] tools/call → HTTP {status}", output)
        self.assertNotIn("apim-key", output)

    def test_catalog_does_not_report_success_when_the_gateway_denies_tools_list(self):
        demo = demo2_ai_gateway_mcp
        self.enterContext(patch.object(demo, "load_settings", return_value=self.settings))
        self.enterContext(patch.object(demo, "apim_subscription_headers", return_value={}))
        session = self.enterContext(patch.object(demo, "McpSession")).return_value.__enter__.return_value
        session.initialize.return_value = McpReply(200, httpx.Headers(), {"result": {}}, "")
        session.list_tools.return_value = McpReply(403, httpx.Headers(), None, "Forbidden")
        with self.assertRaisesRegex(SystemExit, "tools/list.*HTTP 403"):
            demo.list_tools("apim")
