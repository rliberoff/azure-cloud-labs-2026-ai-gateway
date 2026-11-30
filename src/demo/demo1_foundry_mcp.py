"""Demo 1: a Foundry agent calls Microsoft Learn through an explicit API Management MCP route.

Terraform creates the agent and its project connection with the full gateway endpoint; Foundry does not register
or rewrite it. This client checks the configured route and shows the outcome of each tool call without changing the
agent.
"""

from __future__ import annotations

import argparse

from azure.ai.projects import AIProjectClient
from openai import APIStatusError

from demo.config import Settings, credential, load_settings

AGENT_HINT = "Ejecuta 'azd provision resources' para que Terraform cree el agente."
# Each question chains a few tool calls, so a short burst is enough to reach a low rate limit.
DEFAULT_QUESTION = "Busca en Microsoft Learn qué es Azure API Management y resúmelo en dos frases."


def _project(settings: Settings) -> AIProjectClient:
    return AIProjectClient(endpoint=settings.output("FOUNDRY_PROJECT_ENDPOINT"), credential=credential())


def review() -> bool:
    settings = load_settings()
    agent_name = settings.require("FOUNDRY_AGENT_NAME", AGENT_HINT)
    expected_url = settings.output("APIM_MCP_URL").rstrip("/")

    with _project(settings) as project:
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
        calls, answer = _run(project, agent_name, question)

    for call in calls:
        print(f"→ {call}")
    print(f"\n{answer}")


def burst(times: int, question: str) -> None:
    settings = load_settings()
    agent_name = settings.require("FOUNDRY_AGENT_NAME", AGENT_HINT)
    print(f"{times} preguntas seguidas al agente {agent_name}.\n")

    with _project(settings) as project:
        for attempt in range(1, times + 1):
            try:
                calls, _ = _run(project, agent_name, question)
            except APIStatusError as error:
                calls = [f"HTTP {error.status_code} de Foundry: {error.message}"]
            print(f"[{attempt:02d}] " + ("; ".join(calls) if calls else "sin llamadas a herramientas"))

    print("\nLos errores 429 y 403 los pone API Management: el agente y el servidor MCP no han cambiado.")


def main() -> None:
    parser = argparse.ArgumentParser(description="Demo 1: gobernar un servidor MCP desde Foundry.")
    commands = parser.add_subparsers(dest="command", required=True)

    commands.add_parser("revisar", help="Comprueba que la herramienta MCP del agente apunta a API Management.")

    command = commands.add_parser("preguntar", help="Pregunta al agente y muestra sus llamadas MCP.")
    command.add_argument("pregunta", nargs="?", default=DEFAULT_QUESTION)

    command = commands.add_parser("rafaga", help="Preguntas seguidas para ver el límite y el filtro por IP.")
    command.add_argument("--veces", type=int, default=5, help="Número de preguntas (por defecto 5).")
    command.add_argument("--pregunta", default=DEFAULT_QUESTION)

    args = parser.parse_args()
    if args.command == "revisar":
        raise SystemExit(0 if review() else 1)
    elif args.command == "preguntar":
        ask(args.pregunta)
    else:
        burst(args.veces, args.pregunta)


if __name__ == "__main__":
    main()
