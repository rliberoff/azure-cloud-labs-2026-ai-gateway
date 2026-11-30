"""A2A agent of demo 3: a glossary that explains AI and Azure terms in plain Spanish.

The agent speaks A2A over JSON-RPC, the only binding that API Management accepts for A2A agent APIs. Its agent
card is served in the A2A 0.3 format that the API Management import reads, and the JSON-RPC endpoint accepts both
the 0.3 method names (message/send) and the 1.0 ones (SendMessage).

The model is the Foundry deployment of the demo, called with the managed identity of the container app.
"""

from __future__ import annotations

import os

from a2a.compat.v0_3.conversions import to_compat_agent_card
from a2a.helpers import get_message_text, new_task_from_user_message, new_text_message, new_text_part
from a2a.server.agent_execution import AgentExecutor, RequestContext
from a2a.server.events import EventQueue
from a2a.server.request_handlers import DefaultRequestHandler
from a2a.server.routes import create_jsonrpc_routes
from a2a.server.tasks import InMemoryTaskStore, TaskUpdater
from a2a.types import AgentCapabilities, AgentCard, AgentInterface, AgentProvider, AgentSkill
from a2a.utils.errors import UnsupportedOperationError
from azure.identity.aio import DefaultAzureCredential, get_bearer_token_provider
from openai import APIError, AsyncOpenAI
from starlette.applications import Starlette
from starlette.requests import Request
from starlette.responses import JSONResponse
from starlette.routing import Route

COGNITIVE_SERVICES_SCOPE = "https://cognitiveservices.azure.com/.default"
AGENT_CARD_PATH = "/.well-known/agent-card.json"

INSTRUCTIONS = (
    "Eres el glosario de la recepción: explicas términos de IA y de Azure a personas que empiezan. "
    "Responde siempre en español, en un máximo de tres frases, con una comparación de la vida cotidiana. "
    "Si usas una sigla, explícala la primera vez. Si te preguntan algo que no es un término técnico, "
    "di con amabilidad que solo explicas términos."
)


def _required_env(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        raise RuntimeError(f"The environment variable {name} is not set.")
    return value


FOUNDRY_OPENAI_V1_ENDPOINT = _required_env("FOUNDRY_OPENAI_V1_ENDPOINT").rstrip("/")
MODEL = _required_env("FOUNDRY_MODEL_DEPLOYMENT_NAME")
PUBLIC_URL = _required_env("A2A_PUBLIC_URL")
# The default model is a reasoning model, so a low effort keeps answers fast. Set an empty value for models
# without reasoning support.
REASONING_EFFORT = os.environ.get("MODEL_REASONING_EFFORT", "low").strip() or None

credential = DefaultAzureCredential()
model_client = AsyncOpenAI(
    base_url=f"{FOUNDRY_OPENAI_V1_ENDPOINT}/",
    api_key=get_bearer_token_provider(credential, COGNITIVE_SERVICES_SCOPE),
)


class GlossaryExecutor(AgentExecutor):
    """Answers each message with a single text artifact and completes the task."""

    async def execute(self, context: RequestContext, event_queue: EventQueue) -> None:
        task = context.current_task or new_task_from_user_message(context.message)
        if context.current_task is None:
            await event_queue.enqueue_event(task)

        updater = TaskUpdater(event_queue=event_queue, task_id=task.id, context_id=task.context_id)
        question = get_message_text(context.message).strip()
        if not question:
            await updater.failed(new_text_message("Envíame el término que quieres que te explique."))
            return

        try:
            response = await model_client.responses.create(
                model=MODEL,
                instructions=INSTRUCTIONS,
                input=question,
                **({"reasoning": {"effort": REASONING_EFFORT}} if REASONING_EFFORT else {}),
            )
        except APIError as error:
            status = getattr(error, "status_code", None)
            detail = f" (HTTP {status})" if status else ""
            await updater.failed(new_text_message(f"No he podido consultar el modelo{detail}."))
            return

        await updater.add_artifact(parts=[new_text_part(text=response.output_text, media_type="text/plain")])
        await updater.complete()

    async def cancel(self, context: RequestContext, event_queue: EventQueue) -> None:
        # Each task finishes within a single request, so there is never a running task to cancel.
        raise UnsupportedOperationError()


agent_card = AgentCard(
    name="Glosario de la recepción",
    description="Explica términos de IA y de Azure en español sencillo, con una comparación cotidiana.",
    version="1.0.0",
    provider=AgentProvider(organization="Azure Cloud Lab 2026", url="https://www.azurecloudlab.net/"),
    default_input_modes=["text/plain"],
    default_output_modes=["text/plain"],
    capabilities=AgentCapabilities(streaming=False),
    supported_interfaces=[AgentInterface(protocol_binding="JSONRPC", url=PUBLIC_URL, protocol_version="0.3")],
    skills=[
        AgentSkill(
            id="explicar-termino",
            name="Explicar un término",
            description="Explica en tres frases un término de IA o de Azure, sin siglas sin explicar.",
            tags=["glosario", "ia", "azure"],
            examples=["¿Qué es MCP?", "¿Qué es un AI Gateway?", "¿Qué es un token?"],
        )
    ],
)

# The card is computed once: it only depends on the environment of the container.
agent_card_v0_3 = to_compat_agent_card(agent_card).model_dump(mode="json", by_alias=True, exclude_none=True)


async def get_agent_card(_: Request) -> JSONResponse:
    return JSONResponse(agent_card_v0_3)


request_handler = DefaultRequestHandler(
    agent_executor=GlossaryExecutor(),
    task_store=InMemoryTaskStore(),
    agent_card=agent_card,
)

app = Starlette(
    routes=[
        Route(AGENT_CARD_PATH, get_agent_card, methods=["GET"]),
        *create_jsonrpc_routes(request_handler, "/", enable_v0_3_compat=True),
    ],
)
