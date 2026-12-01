"""Demo scripts of the session "Ni un agente sin pasar por Recepción"."""

from datetime import datetime
from zoneinfo import ZoneInfo


def print_request(label: str) -> None:
	started = datetime.now(ZoneInfo("Europe/Madrid"))
	print(f"[{started:%Y-%m-%d %H:%M:%S %Z}] {label}", flush=True)
