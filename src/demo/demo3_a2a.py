"""Demo 3: an A2A agent published behind API Management.

The glossary agent runs in Azure Container Apps. API Management imports it from its agent card (an A2A API
created in the Azure portal), rewrites that card so it points to the gateway, and asks every caller for a
subscription key. The agent code does not change.
"""

from __future__ import annotations

import argparse
import json
import uuid
from typing import Any

import httpx

from demo import print_request
from demo.config import Settings, apim_subscription_headers, load_settings

APIM_HINT = (
    "Importa el agente en API Management y copia las URL de la página Overview de la API con "
    "'azd env set APIM_A2A_URL <Base URL>' y 'azd env set APIM_A2A_AGENT_CARD_URL <Agent card URL>'."
)
DEFAULT_QUESTION = "¿Qué es un AI Gateway?"


def _subscription_headers(settings: Settings) -> dict[str, str]:
    return apim_subscription_headers(settings, settings.output("APIM_A2A_SUBSCRIPTION_ID"))


def _send_message(url: str, question: str, headers: dict[str, str]) -> httpx.Response:
    """Send an A2A message/send request, the JSON-RPC method of the A2A 0.3 card that API Management imports."""
    payload = {
        "jsonrpc": "2.0",
        "id": str(uuid.uuid4()),
        "method": "message/send",
        "params": {
            "message": {
                "kind": "message",
                "role": "user",
                "messageId": str(uuid.uuid4()),
                "parts": [{"kind": "text", "text": question}],
            }
        },
    }
    return httpx.post(url, json=payload, headers=headers, timeout=60)


def _answer(response: httpx.Response) -> str:
    """Text of the agent answer, or the reason why there is none."""
    if response.status_code != 200:
        return " ".join(response.text.split())[:200]

    body = response.json()
    if "error" in body:
        return f"error JSON-RPC: {body['error'].get('message')}"

    result: dict[str, Any] = body.get("result", {})
    parts = [part for artifact in result.get("artifacts", []) for part in artifact.get("parts", [])]
    if not parts:
        parts = (result.get("status", {}).get("message") or result).get("parts", [])
    state = result.get("status", {}).get("state")
    text = " ".join(part.get("text", "") for part in parts).strip()
    return f"[{state}] {text}" if state and state != "completed" else text


def _describe_card(title: str, card: dict[str, Any]) -> None:
    print(f"== {title} ==")
    print(f"Nombre:                 {card.get('name')}")
    print(f"Dirección (url):        {card.get('url')}")
    print(f"Transporte preferido:   {card.get('preferredTransport')}")
    print(f"Otras interfaces:       {json.dumps(card.get('additionalInterfaces', []), ensure_ascii=False)}")
    print(f"Esquemas de seguridad:  {json.dumps(card.get('securitySchemes', {}), ensure_ascii=False)}")
    print(f"Requisitos:             {json.dumps(card.get('security', []), ensure_ascii=False)}\n")


def show_cards() -> None:
    settings = load_settings()
    print_request("Consulta de la tarjeta A2A directa")
    direct = httpx.get(settings.output("A2A_AGENT_CARD_URL"), timeout=30)
    direct.raise_for_status()
    _describe_card("Tarjeta del agente (directa, Azure Container Apps)", direct.json())

    gateway_card_url = settings.require("APIM_A2A_AGENT_CARD_URL", APIM_HINT)
    headers = _subscription_headers(settings)
    print_request("Consulta de la tarjeta A2A en APIM")
    gateway = httpx.get(gateway_card_url, headers=headers, timeout=30)
    if gateway.status_code != 200:
        print(f"La tarjeta a través de API Management responde HTTP {gateway.status_code}: {gateway.text[:200]}")
        return
    _describe_card("Tarjeta a través de API Management (reescrita)", gateway.json())


def ask(question: str, direct: bool) -> None:
    settings = load_settings()
    if direct:
        url, headers = settings.output("A2A_AGENT_URL"), {}
    else:
        url = settings.require("APIM_A2A_URL", APIM_HINT)
        headers = _subscription_headers(settings)

    print_request(f"POST {url} (message/send)")
    response = _send_message(url, question, headers)
    print(f"HTTP {response.status_code}\n{_answer(response)}")


def ask_without_key(question: str) -> None:
    settings = load_settings()
    url = settings.require("APIM_A2A_URL", APIM_HINT)
    print_request(f"POST {url} (message/send) sin clave de suscripción")
    response = _send_message(url, question, {})
    print(f"HTTP {response.status_code}\n{_answer(response)}")


def burst(times: int, question: str) -> None:
    settings = load_settings()
    url = settings.require("APIM_A2A_URL", APIM_HINT)
    headers = _subscription_headers(settings)
    print(f"{times} mensajes seguidos a {url}\n")

    counts: dict[int, int] = {}
    for attempt in range(1, times + 1):
        print_request(f"[{attempt:02d}] A2A message/send")
        response = _send_message(url, question, headers)
        counts[response.status_code] = counts.get(response.status_code, 0) + 1
        print(f"[{attempt:02d}] HTTP {response.status_code} · {_answer(response)[:90]}")

    summary = ", ".join(f"HTTP {status}: {total}" for status, total in sorted(counts.items()))
    print(f"\nResumen: {summary}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Demo 3: un agente A2A detrás de API Management.")
    commands = parser.add_subparsers(dest="command", required=True)

    commands.add_parser("tarjeta", help="Compara la tarjeta del agente con la que publica API Management.")

    command = commands.add_parser("preguntar", help="Envía un mensaje A2A a través de API Management.")
    command.add_argument("pregunta", nargs="?", default=DEFAULT_QUESTION)
    command.add_argument("--directo", action="store_true", help="Llama al agente sin pasar por API Management.")

    command = commands.add_parser("sin-clave", help="Envía un mensaje A2A sin clave de suscripción.")
    command.add_argument("pregunta", nargs="?", default=DEFAULT_QUESTION)

    command = commands.add_parser("rafaga", help="Mensajes seguidos para ver una política de límite.")
    command.add_argument("--veces", type=int, default=8, help="Número de mensajes (por defecto 8).")
    command.add_argument("--pregunta", default=DEFAULT_QUESTION)

    args = parser.parse_args()
    if args.command == "tarjeta":
        show_cards()
    elif args.command == "preguntar":
        ask(args.pregunta, args.directo)
    elif args.command == "sin-clave":
        ask_without_key(args.pregunta)
    else:
        burst(args.veces, args.pregunta)


if __name__ == "__main__":
    main()
