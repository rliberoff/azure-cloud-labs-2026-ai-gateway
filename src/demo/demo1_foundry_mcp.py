"""Demo 1: a Foundry agent calls Microsoft Learn through an explicit API Management MCP route.

Terraform creates the agent and its project connection with the full gateway endpoint; Foundry does not register
or rewrite it. This client checks the configured route and shows the outcome of each tool call without changing the
agent. The rate-limit test calls the same MCP route directly, without waiting for model inference.
"""

from __future__ import annotations

import argparse

import httpx
from azure.ai.projects import AIProjectClient
from openai import APIConnectionError, APIStatusError

from demo import print_request
from demo.config import Settings, apim_subscription_headers, credential, load_settings
from demo.mcp_http import McpSession

AGENT_HINT = "Ejecuta 'azd provision resources' para que Terraform cree el agente."
DEFAULT_QUESTION = "Busca en Microsoft Learn qué es Azure API Management y resúmelo en dos frases."


def _project(settings: Settings) -> AIProjectClient:
    return AIProjectClient(endpoint=settings.output("FOUNDRY_PROJECT_ENDPOINT"), credential=credential())


def review() -> bool:
    settings = load_settings()
    agent_name = settings.require("FOUNDRY_AGENT_NAME", AGENT_HINT)
    expected_url = settings.output("APIM_MCP_URL").rstrip("/")

    with _project(settings) as project:
        print_request(f"Consulta del agente {agent_name}")
        agent = project.agents.get(agent_name)
        latest = agent.versions.latest
        print(f"Agente {agent.name}, versión {latest.version}, modelo {getattr(latest.definition, 'model', '?')}\n")

        tools = getattr(latest.definition, "tools", None) or []
        mcp_tools = [tool for tool in tools if tool.type == "mcp"]
        if not mcp_tools:
            print("El agente no tiene herramientas MCP. Ejecuta 'azd provision resources' para restaurarlas.")
            return False

        all_routed = True
        for tool in mcp_tools:
            url = tool.server_url
            if tool.project_connection_id:
                print_request("Consulta de la conexión MCP en Foundry")
                url = project.connections.get(tool.project_connection_id.rsplit("/", 1)[-1]).target
            print(f"Herramienta MCP '{tool.server_label}'")
            if url and url.rstrip("/") == expected_url:
                print(f"  Pasa por API Management: {expected_url}")
            else:
                print(f"  La ruta no coincide con {expected_url}. Ejecuta 'azd provision resources' para restaurarla.")
                all_routed = False
        return all_routed


def _run(project: AIProjectClient, agent_name: str, question: str) -> tuple[list[str], str]:
    """Invoke the agent, approve its MCP calls and return one line per tool call plus the answer."""
    client = project.get_openai_client()
    agent = {"agent_reference": {"name": agent_name, "type": "agent_reference"}}

    response = client.responses.create(input=question, extra_body=agent)
    calls: list[str] = []
    while True:
        for item in response.output:
            if item.type == "mcp_call":
                outcome = f"error: {item.error}" if item.error else "correcta"
                calls.append(f"{item.server_label}.{item.name} → {outcome}")
            elif item.type == "mcp_list_tools" and item.error:
                calls.append(f"{item.server_label} (lista de herramientas) → error: {item.error}")
        if response.error:
            calls.append(f"respuesta fallida: {response.error.message}")

        approvals = [item for item in response.output if item.type == "mcp_approval_request"]
        if not approvals:
            return calls, response.output_text

        # The demo agent may ask for approval of each call; the presenter approves them all.
        print_request("Envío de aprobaciones MCP a Foundry")
        response = client.responses.create(
            previous_response_id=response.id,
            input=[
                {"type": "mcp_approval_response", "approval_request_id": item.id, "approve": True} for item in approvals
            ],
            extra_body=agent,
        )


def ask(question: str) -> None:
    settings = load_settings()
    agent_name = settings.require("FOUNDRY_AGENT_NAME", AGENT_HINT)

    with _project(settings) as project:
        print_request("Pregunta a Foundry")
        calls, answer = _run(project, agent_name, question)

    for call in calls:
        print(f"→ {call}")
    print(f"\n{answer}")


def burst(times: int, query: str) -> None:
    settings = load_settings()
    url = settings.output("APIM_MCP_URL")
    headers = apim_subscription_headers(settings, settings.output("APIM_MCP_SUBSCRIPTION_ID"))
    print(f"{times} llamadas a microsoft_docs_search en APIM, sin pasar por Foundry.\n")

    with McpSession(url, headers) as session:
        try:
            init = session.initialize()
        except httpx.RequestError as error:
            raise SystemExit(f"Sin respuesta HTTP al inicializar MCP: {error}") from error
        if not init.ok:
            raise SystemExit(f"initialize → {init.summary()}")

        for attempt in range(1, times + 1):
            try:
                reply = session.call_tool("microsoft_docs_search", {"query": query})
            except httpx.RequestError as error:
                print(f"[{attempt:02d}] tools/call → sin respuesta HTTP: {error}")
                continue
            retry_after = reply.headers.get("Retry-After")
            suffix = f" · Retry-After: {retry_after}" if retry_after else ""
            print(f"[{attempt:02d}] tools/call → {reply.summary()}{suffix}")


def burst_agent(times: int, question: str) -> None:
    settings = load_settings()
    agent_name = settings.require("FOUNDRY_AGENT_NAME", AGENT_HINT)
    print(f"{times} preguntas seguidas al agente {agent_name}.\n")

    with _project(settings) as project:
        for attempt in range(1, times + 1):
            print_request(f"[{attempt:02d}] Pregunta a Foundry")
            try:
                calls, _ = _run(project, agent_name, question)
            except APIStatusError as error:
                parts = [f"Foundry HTTP {error.status_code}"]
                if error.code:
                    parts.append(error.code)
                message = error.body.get("message") if isinstance(error.body, dict) else None
                if (
                    error.status_code == 400
                    and error.code == "tool_user_error"
                    and message == "A user error occurred while executing a tool call."
                ):
                    parts.append(
                        "falló la llamada a la herramienta; Foundry no indicó el motivo. "
                        "Consulta ApiManagementGatewayLogs para comprobar la causa."
                    )
                else:
                    parts.append(message if isinstance(message, str) and message else error.message)
                if error.request_id:
                    parts.append(f"request_id de Foundry: {error.request_id}")
                calls = [" · ".join(parts)]
            except APIConnectionError as error:
                calls = [f"Error de conexión con Foundry: {error}"]
            print(f"[{attempt:02d}] " + ("; ".join(calls) if calls else "sin llamadas a herramientas"))


def main() -> None:
    parser = argparse.ArgumentParser(description="Demo 1: gobernar un servidor MCP desde Foundry.")
    commands = parser.add_subparsers(dest="command", required=True)

    commands.add_parser("revisar", help="Comprueba que la herramienta MCP del agente apunta a API Management.")

    command = commands.add_parser("preguntar", help="Pregunta al agente y muestra sus llamadas MCP.")
    command.add_argument("pregunta", nargs="?", default=DEFAULT_QUESTION)

    command = commands.add_parser("rafaga", help="Prueba el límite con llamadas MCP directas a APIM.")
    command.add_argument("--veces", type=int, default=6, help="Número de intentos (por defecto 6).")
    command.add_argument("--agente", action="store_true", help="Envía preguntas por Foundry en lugar de tools/call.")
    command.add_argument("--consulta", "--pregunta", help="Texto de búsqueda o pregunta para --agente.")

    args = parser.parse_args()
    if args.command == "revisar":
        raise SystemExit(0 if review() else 1)
    elif args.command == "preguntar":
        ask(args.pregunta)
    else:
        if args.veces < 1:
            parser.error("--veces debe ser mayor que cero")
        if args.agente:
            burst_agent(args.veces, args.consulta or DEFAULT_QUESTION)
        else:
            burst(args.veces, args.consulta or "Azure API Management")


if __name__ == "__main__":
    main()
