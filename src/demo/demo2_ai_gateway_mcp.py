"""Demo 2: a federated MCP server in Azure AI Gateway, used by a Microsoft Agent Framework agent.

By default, the agent uses the federated MCP endpoint with a namespace, allow list and per-identity limits.
Select APIM to call the Learn MCP proxy instead. Both paths use the model alias in Azure AI Gateway.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import warnings

import httpx2
from agent_framework import Agent, MCPStreamableHTTPTool
from agent_framework.openai import OpenAIChatClient
from azure.identity import get_bearer_token_provider
from mcp import Client, MCPDeprecationWarning
from mcp.client.streamable_http import streamable_http_client

from demo import print_request
from demo.config import Settings, apim_subscription_headers, credential, load_settings
from demo.mcp_http import McpSession

# AzureCliCredential converts this SDK scope to the gateway resource for az account get-access-token.
AI_GATEWAY_SCOPE = "https://ai.gateway.azure.com/.default"

INSTRUCTIONS = (
    "Eres un asistente para personas que empiezan con Azure. Busca siempre en Microsoft Learn con tus "
    "herramientas antes de responder, responde en español en un máximo de cinco frases y cita la página de "
    "Microsoft Learn que hayas usado."
)

RESPONSE_HEADERS = ("Retry-After", "X-RateLimit-Remaining", "X-RateLimit-Limit")
RETRYABLE_MCP_METHODS = {"initialize", "notifications/initialized", "ping", "tools/list"}
RETRYABLE_MCP_TOOLS = {"learn_microsoft_docs_search", "learn_microsoft_code_sample_search"}


class RateLimitRetryTransport(httpx2.AsyncBaseTransport):
    def __init__(self, transport: httpx2.AsyncBaseTransport) -> None:
        self._transport = transport

    async def handle_async_request(self, request: httpx2.Request) -> httpx2.Response:
        retryable = False
        if request.method == "POST":
            try:
                payload = json.loads(await request.aread())
                method = payload.get("method")
                retryable = method in RETRYABLE_MCP_METHODS or (
                    method == "tools/call" and payload.get("params", {}).get("name") in RETRYABLE_MCP_TOOLS
                )
            except (ValueError, AttributeError):
                pass

        for attempt in range(4):
            response = await self._transport.handle_async_request(request)
            retry_after = response.headers.get("Retry-After", "")
            if not (
                retryable
                and response.status_code == 429
                and attempt < 3
                and retry_after.isascii()
                and retry_after.isdecimal()
                and int(retry_after) <= 60
            ):
                return response
            delay = max(1, int(retry_after))
            await response.aclose()
            print(f"Servidor MCP: límite alcanzado; reintentando en {delay} s.")
            await asyncio.sleep(delay)
        raise RuntimeError("Unreachable retry state")

    async def aclose(self) -> None:
        await self._transport.aclose()


def _authorization_header() -> dict[str, str]:
    token = credential().get_token(AI_GATEWAY_SCOPE).token
    return {"Authorization": f"Bearer {token}"}


def _allowed_tools(settings: Settings) -> list[str]:
    return json.loads(settings.output("AI_GATEWAY_MCP_ALLOWED_TOOLS"))


def _mcp_connection(settings: Settings, gateway: str) -> tuple[str, dict[str, str]]:
    if gateway == "ai-gateway":
        return settings.output("AI_GATEWAY_MCP_URL"), _authorization_header()
    if gateway == "apim":
        url = settings.output("APIM_MCP_URL")
        return url, apim_subscription_headers(settings, settings.output("APIM_MCP_SUBSCRIPTION_ID"))
    raise ValueError(f"Unknown MCP gateway: {gateway}")


def list_tools(gateway: str = "ai-gateway") -> None:
    settings = load_settings()
    url, headers = _mcp_connection(settings, gateway)
    allowed = set(_allowed_tools(settings)) if gateway == "ai-gateway" else None
    print(f"Servidor MCP ({gateway}): {url}\n")

    with McpSession(url, headers) as session:
        reply = session.initialize()
        if not reply.ok:
            raise SystemExit(f"initialize → {reply.summary()}")

        server = reply.result.get("serverInfo", {})
        print(f"Protocolo {reply.result.get('protocolVersion')} · servidor {server.get('name', '?')}\n")

        reply = session.list_tools()
        if not reply.ok:
            raise SystemExit(f"tools/list → {reply.summary()}")
        print(f"tools/list → {reply.summary()}")
        for tool in reply.result.get("tools", []):
            mark = ""
            if allowed is not None:
                mark = " (permitida)" if tool["name"] in allowed else " (NO está en la lista permitida)"
            description = (tool.get("description") or "").strip().splitlines()
            print(f"  · {tool['name']}{mark}")
            if description:
                print(f"    {description[0][:110]}")


def burst(calls: int, query: str, tool: str | None) -> None:
    settings = load_settings()
    url = settings.output("AI_GATEWAY_MCP_URL")
    tool_name = tool or _allowed_tools(settings)[0]
    print(f"Ráfaga de {calls} llamadas a {tool_name} a través de {url}\n")

    counts: dict[int, int] = {}
    with McpSession(url, _authorization_header()) as session:
        reply = session.initialize()
        print(f"[00] initialize → {reply.summary()}")
        if not reply.ok:
            return

        for attempt in range(1, calls + 1):
            reply = session.call_tool(tool_name, {"query": query})
            counts[reply.status_code] = counts.get(reply.status_code, 0) + 1
            headers = ", ".join(f"{name}: {reply.headers[name]}" for name in RESPONSE_HEADERS if name in reply.headers)
            print(f"[{attempt:02d}] tools/call → {reply.summary()}" + (f" · {headers}" if headers else ""))

    summary = ", ".join(f"HTTP {status}: {total}" for status, total in sorted(counts.items()))
    print(f"\nResumen: {summary}")
    print("Las normas viven en el servidor de herramientas del gateway: ni el agente ni el servidor MCP cambian.")


async def ask(question: str, gateway: str = "ai-gateway") -> None:
    settings = load_settings()
    model_base_url = settings.output("AI_GATEWAY_MODEL_BASE_URL")
    model_alias = settings.output("AI_GATEWAY_MODEL_ALIAS")
    mcp_url, mcp_headers = await asyncio.to_thread(_mcp_connection, settings, gateway)
    print(f"Modelo: alias '{model_alias}' en {model_base_url}")
    print(f"Herramientas ({gateway}): {mcp_url}\n")

    token_provider = get_bearer_token_provider(credential(), AI_GATEWAY_SCOPE)

    async def gateway_token() -> str:
        # The client is asynchronous and the credential is not, so the token is fetched off the event loop.
        return await asyncio.to_thread(token_provider)

    client = OpenAIChatClient(model=model_alias, base_url=model_base_url, api_key=gateway_token)
    with warnings.catch_warnings():
        warnings.filterwarnings(
            "ignore",
            message="ping is removed as of 2026-07-28; the method only works under mode='legacy'\\.",
            category=MCPDeprecationWarning,
            module=r"^agent_framework\._mcp$",
        )
        retry_transport = RateLimitRetryTransport(httpx2.AsyncHTTPTransport()) if gateway == "ai-gateway" else None
        async with httpx2.AsyncClient(headers=mcp_headers, timeout=30, transport=retry_transport) as http_client:
            transport = streamable_http_client(mcp_url, http_client=http_client)
            async with Client(transport, mode="legacy", read_timeout_seconds=210) as mcp_client:
                tools = MCPStreamableHTTPTool(
                    name="recepcion",
                    mcp_client=mcp_client,
                    load_prompts=False,
                    approval_mode="never_require",
                )
                async with Agent(
                    client=client, name="asistente-learn", instructions=INSTRUCTIONS, tools=tools
                ) as agent:
                    print_request("Pregunta al agente de Azure AI Gateway")
                    response = await agent.run(question)

    for message in response.messages:
        for content in message.contents:
            if content.type == "function_call":
                print(f"→ herramienta {content.name}({content.arguments})")
    print(f"\n{response.text}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Demo 2: MCP federado en Azure AI Gateway.")
    commands = parser.add_subparsers(dest="command", required=True)

    tools_command = commands.add_parser("herramientas", help="Lista las herramientas que el gateway publica.")

    command = commands.add_parser("rafaga", help="Llamadas seguidas a una herramienta para ver el límite.")
    command.add_argument("--veces", type=int, default=8, help="Número de llamadas (por defecto 8).")
    command.add_argument("--consulta", default="Azure API Management", help="Texto que se busca en Microsoft Learn.")
    command.add_argument("--herramienta", help="Herramienta que se llama (por defecto, la primera permitida).")

    command = commands.add_parser("preguntar", help="Pregunta al agente de Microsoft Agent Framework.")
    command.add_argument("pregunta", nargs="?", default="¿Qué es un servidor MCP en Azure API Management?")
    for subcommand in (tools_command, command):
        subcommand.add_argument(
            "--mcp",
            choices=("ai-gateway", "apim"),
            default="ai-gateway",
            help="Gateway para las herramientas. El modelo usa siempre Azure AI Gateway.",
        )

    args = parser.parse_args()
    if args.command == "herramientas":
        list_tools(args.mcp)
    elif args.command == "rafaga":
        burst(args.veces, args.consulta, args.herramienta)
    else:
        asyncio.run(ask(args.pregunta, args.mcp))


if __name__ == "__main__":
    main()
