"""Demo settings read from the selected azd environment.

The azd environment is the single source of configuration: Terraform outputs land there after each
`azd provision`, and the values created in a portal during the demo are added with `azd env set`. The scripts
never need a hand-written .env file.
"""

from __future__ import annotations

import json
import shutil
import subprocess
from dataclasses import dataclass
from functools import lru_cache

from azure.identity import DefaultAzureCredential
from azure.mgmt.apimanagement import ApiManagementClient


@dataclass(frozen=True)
class Settings:
    """Values of the selected azd environment."""

    values: dict[str, str]

    def require(self, key: str, hint: str) -> str:
        """Return a value, or explain how to create it when the environment does not have it yet."""
        value = self.values.get(key, "").strip()
        if not value:
            raise SystemExit(f"Falta {key} en el entorno de azd. {hint}")
        return value

    def output(self, key: str) -> str:
        """Return a value written by the resources layer."""
        return self.require(key, "Ejecuta 'azd provision' y vuelve a intentarlo.")


def _read_azd_values() -> dict[str, str]:
    azd = shutil.which("azd")
    if azd is None:
        raise SystemExit("No se encuentra la Azure Developer CLI (azd) en el PATH.")

    result = subprocess.run(
        [azd, "env", "get-values", "--output", "json"],
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        raise SystemExit(f"'azd env get-values' ha fallado: {result.stderr.strip()}")

    return json.loads(result.stdout)


@lru_cache(maxsize=1)
def load_settings() -> Settings:
    """Load the values of the selected azd environment."""
    return Settings(values=_read_azd_values())


@lru_cache(maxsize=1)
def credential() -> DefaultAzureCredential:
    """Credential of the presenter, normally the Azure CLI sign-in."""
    return DefaultAzureCredential()


def apim_subscription_headers(settings: Settings, subscription_id: str) -> dict[str, str]:
    """Read the specified APIM subscription key at runtime without persisting it in azd."""
    with ApiManagementClient(credential(), settings.output("AZURE_SUBSCRIPTION_ID")) as management:
        keys = management.subscription.list_secrets(
            settings.output("AZURE_RESOURCE_GROUP"), settings.output("APIM_NAME"), subscription_id
        )
    if not keys.primary_key:
        raise RuntimeError("API Management returned no primary subscription key.")
    return {"Ocp-Apim-Subscription-Key": keys.primary_key}
