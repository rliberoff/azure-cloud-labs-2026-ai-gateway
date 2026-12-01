"""Minimal MCP client over Streamable HTTP that keeps the HTTP status of every request visible.

The agents of the demo use Microsoft Agent Framework, which hides transport details. To show the gateway rules
at work (a 429 from the rate limit, a 403 from the IP filter) the demo also sends plain MCP JSON-RPC requests
and prints what the gateway answers.
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from itertools import count
from typing import Any

import httpx

from demo import print_request

# Requested protocol version; the server answers with the version it agrees to, which every later request sends.
PROTOCOL_VERSION = "2025-11-25"


@dataclass(frozen=True)
class McpReply:
    """HTTP status, relevant headers and JSON-RPC message of one request."""

    status_code: int
    headers: httpx.Headers
    message: dict[str, Any] | None
    body: str

    @property
    def ok(self) -> bool:
        return 200 <= self.status_code < 300 and self.message is not None and "error" not in self.message

    @property
    def result(self) -> dict[str, Any]:
        return (self.message or {}).get("result", {})

    def summary(self) -> str:
        """One line describing the outcome, for the console."""
        if self.ok:
            tool_error = " · la herramienta devolvió un error" if self.result.get("isError") else ""
            return f"HTTP {self.status_code}{tool_error}"
        if self.message is not None and "error" in self.message:
            return f"HTTP {self.status_code} · error JSON-RPC {self.message['error'].get('message', '')}"
        detail = " ".join(self.body.split())[:160]
        return f"HTTP {self.status_code} · {detail}" if detail else f"HTTP {self.status_code}"


class McpSession:
    """One MCP session against a Streamable HTTP endpoint."""

    def __init__(self, url: str, headers: dict[str, str]) -> None:
        self._url = url
        self._http = httpx.Client(headers=headers, timeout=60)
        self._ids = count(1)
        self._session_id: str | None = None
        self._protocol_version: str | None = None

    def __enter__(self) -> McpSession:
        return self

    def __exit__(self, *_: object) -> None:
        self._http.close()

    def _headers(self) -> dict[str, str]:
        headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
        if self._protocol_version:
            headers["MCP-Protocol-Version"] = self._protocol_version
        if self._session_id:
            headers["Mcp-Session-Id"] = self._session_id
        return headers

    def _post(self, payload: dict[str, Any]) -> McpReply:
        print_request(f"MCP {payload['method']}")
        response = self._http.post(self._url, json=payload, headers=self._headers())
        session_id = response.headers.get("Mcp-Session-Id")
        if session_id:
            self._session_id = session_id
        return McpReply(
            status_code=response.status_code,
            headers=response.headers,
            message=_parse_message(response, payload.get("id")),
            body=response.text,
        )

    def _request(self, method: str, params: dict[str, Any]) -> McpReply:
        return self._post({"jsonrpc": "2.0", "id": next(self._ids), "method": method, "params": params})

    def initialize(self) -> McpReply:
        reply = self._request(
            "initialize",
            {
                "protocolVersion": PROTOCOL_VERSION,
                "capabilities": {},
                "clientInfo": {"name": "demo-recepcion", "version": "1.0.0"},
            },
        )
        if reply.ok:
            self._protocol_version = reply.result.get("protocolVersion", PROTOCOL_VERSION)
            self._post({"jsonrpc": "2.0", "method": "notifications/initialized"})
        return reply

    def list_tools(self) -> McpReply:
        return self._request("tools/list", {})

    def call_tool(self, name: str, arguments: dict[str, Any]) -> McpReply:
        return self._request("tools/call", {"name": name, "arguments": arguments})


def _parse_message(response: httpx.Response, request_id: Any) -> dict[str, Any] | None:
    """Read the JSON-RPC response from a JSON body or from a server-sent events stream."""
    if request_id is None or not response.content:
        return None

    content_type = response.headers.get("Content-Type", "")
    if content_type.startswith("application/json"):
        try:
            message = response.json()
        except ValueError:
            return None
        return message if isinstance(message, dict) and "jsonrpc" in message else None

    if content_type.startswith("text/event-stream"):
        for line in response.text.splitlines():
            if not line.startswith("data:"):
                continue
            try:
                message = json.loads(line.removeprefix("data:").strip())
            except ValueError:
                continue
            if isinstance(message, dict) and message.get("id") == request_id:
                return message
    return None
