# Ni un agente sin pasar por Recepción: APIM y AI Gateway para MCP y A2A

Código de las demos de la sesión de 45 minutos de [Azure Cloud Lab 2026](https://www.azurecloudlab.net/), pensada para principiantes. Tus agentes llaman a herramientas por MCP, hablan con otros agentes por A2A y consumen modelos sin parar; aquí ponemos una recepción delante de todo ese tráfico con Azure API Management (APIM), el AI Gateway de Microsoft Foundry y Azure AI Gateway.

La presentación está en [`docs/AzureCloudLab2026-Ni-un-agente-sin-pasar-por-Recepcion.pptx`](docs/AzureCloudLab2026-Ni-un-agente-sin-pasar-por-Recepcion.pptx) y los pasos de cada demo, incluidos los que se hacen en un portal, en la [guía de la demo](docs/guia-demo.md).

## Las tres demos

| Demo | Qué se ve | Dónde se ponen las normas |
| :--- | :--- | :--- |
| 1. MCP gobernado desde Foundry | Un agente de Foundry usa la herramienta MCP de Microsoft Learn a través del AI Gateway de Foundry, que por debajo es APIM | Políticas `rate-limit-by-key` e `ip-filter` en la API MCP de APIM, desde Azure portal |
| 2. MCP federado en Azure AI Gateway | Un agente de Microsoft Agent Framework usa un único endpoint MCP y el modelo, los dos a través de Azure AI Gateway | Lista de herramientas permitidas, límite de peticiones y de tokens por identidad y filtro por IP, en Terraform |
| 3. A2A en APIM | Un agente A2A en Azure Container Apps se publica detrás de APIM, que reescribe su tarjeta y pide clave de suscripción | Suscripción obligatoria y políticas de la API A2A, desde Azure portal |

En ninguna se cambia el código del servidor MCP ni el de los agentes.

## Arquitectura

```mermaid
flowchart LR
    presenter["Scripts de la demo<br/>(Python + uv)"]

    subgraph azure["Grupo de recursos del entorno"]
        subgraph foundry["Microsoft Foundry"]
            agent["Agente de Foundry<br/>(demo 1, portal)"]
            model["Despliegue gpt-6-luna"]
        end
        subgraph apim["Azure API Management v2"]
            mcpapi["API MCP del AI Gateway<br/>de Foundry (demo 1)"]
            a2aapi["API A2A<br/>(demo 3, portal)"]
        end
        subgraph aigw["Azure AI Gateway"]
            alias["Alias de modelo 'chat'"]
            tools["Servidor MCP federado 'learn'"]
        end
        subgraph aca["Azure Container Apps"]
            glossary["Agente A2A<br/>Glosario de la recepción"]
        end
        appi["Application Insights<br/>y Log Analytics"]
    end

    learn["Servidor MCP<br/>de Microsoft Learn"]

    presenter -- "1. Responses API" --> agent
    agent --> mcpapi --> learn
    presenter -- "2. Entra ID" --> alias --> model
    presenter -- "2. Entra ID" --> tools --> learn
    presenter -- "3. Clave de suscripción" --> a2aapi --> glossary
    glossary -- "Identidad administrada" --> model
    apim --> appi
```

## Arranque rápido

Sigue la [guía de la demo](docs/guia-demo.md) para los requisitos y los pasos en los portales. El despliegue base es este:

```powershell
azd config set auth.useAzCliAuth true
az login --tenant <tenant-id>
az account set --subscription <subscription-id>
azd env new <id-entorno>
azd env set AZURE_SUBSCRIPTION_ID <subscription-id>
azd env set AZURE_LOCATION swedencentral
azd env set APIM_PUBLISHER_EMAIL <tu-email>
azd provision backend --preview
azd provision
azd deploy
uv sync
uv run python -m demo.demo2_ai_gateway_mcp herramientas
```

Todo se levanta con `azd`, que ejecuta Terraform por debajo: nunca hace falta lanzar `terraform` a mano. `azd provision` aprovisiona las dos capas de [`azure.yaml`](azure.yaml) en orden (`backend` y después `resources`), `azd deploy` construye y publica el agente A2A en Azure Container Apps y `uv sync` instala las dependencias de Python. El último comando lista las herramientas que publica Azure AI Gateway.

## Estructura del repositorio

| Ruta | Contenido |
| :--- | :--- |
| [`azure.yaml`](azure.yaml) | Proyecto `azd` con dos capas Terraform, `backend` y `resources`, y el servicio `a2a-agent` |
| [`inf/backend/`](inf/backend/) | Capa 1: almacenamiento del estado remoto de Terraform, sin claves compartidas |
| [`inf/resources/`](inf/resources/) | Capa 2: Microsoft Foundry, API Management, Azure AI Gateway, Azure Container Apps, Log Analytics y Application Insights |
| [`src/demo/`](src/demo/) | Scripts de las tres demos |
| [`src/a2a_agent/`](src/a2a_agent/) | Agente A2A de la demo 3 y su `Dockerfile` |
| [`docs/`](docs/) | Presentación y guía de la demo |

## Coste y limpieza

Los recursos tienen coste mientras existen, sobre todo API Management Basic v2, Azure AI Gateway, la réplica del agente en Azure Container Apps y el consumo de tokens. Al terminar, desconecta el AI Gateway en el portal de Foundry y elimina el entorno:

```powershell
azd down
```

`azd down` elimina las capas en orden inverso a su creación: primero `resources` y después `backend`. Borra también lo que se creó en los portales dentro del grupo de recursos, como las APIs de API Management, y la configuración de los providers purga los recursos con borrado temporal para que puedas volver a crear el entorno con los mismos nombres.
