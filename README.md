# Ni un agente sin pasar por Recepción: APIM y AI Gateway para MCP y A2A

Código de las demos de la sesión de 45 minutos de [Azure Cloud Lab 2026](https://www.azurecloudlab.net/). Un mismo agente puede enviar sus preguntas a un modelo por **Azure AI Gateway** y consultar Microsoft Learn por **Azure API Management (APIM)**. También puedes enviar ambas llamadas por Azure AI Gateway y comparar las herramientas que recibe el agente. Consulta la [presentación en PDF](docs/azure-cloud-lab-2026--ni-un-agente-sin-pasar-por-recepcion%20-%20v1.0.pdf) y la [guía de la demo](docs/guia-demo.md).

El 17 de noviembre, en [Microsoft Ignite 2026](https://techcommunity.microsoft.com/blog/integrationsonazureblog/azure-ai-gateway-is-now-generally-available-ship-faster-stay-in-control/4572644), Microsoft anunció la disponibilidad general de Azure AI Gateway. Lo que estaba en vista previa como nivel de APIM es ahora un recurso independiente (`Microsoft.ApiManagement/aigateways`). APIM (`Microsoft.ApiManagement/service`) conserva sus capacidades de IA y sigue gestionando APIs, políticas y suscripciones. La [comparativa de Microsoft Learn](https://learn.microsoft.com/azure/ai-gateway/compare-api-management-service) explica cuándo usar cada producto.

## Las tres demos

| Demo | Qué se ve | Dónde se ponen las normas |
| :--- | :--- | :--- |
| 1. Foundry con MCP en APIM | Un agente de Foundry usa el endpoint MCP que Terraform publica en APIM para Microsoft Learn | Suscripción limitada a la API; `rate-limit-by-key` e `ip-filter` se muestran en el portal de Azure |
| 2. Un modelo, dos rutas MCP | Un agente de Microsoft Agent Framework usa el alias `chat` en Azure AI Gateway. Para las herramientas elige el servidor federado o el proxy de APIM | El límite de tokens del modelo y el límite de peticiones MCP son configurables. La lista permitida y el filtro IP solo se aplican al MCP federado |
| 3. A2A en APIM | Un agente A2A en Azure Container Apps se publica detrás de APIM, que reescribe su tarjeta y pide clave de suscripción | Suscripción obligatoria y políticas de la API A2A, desde Azure portal |

Cambiar de ruta no requiere modificar el servidor MCP de Microsoft Learn ni desplegar un segundo modelo.

## Arquitectura

```mermaid
flowchart LR
    presenter["Scripts de la demo<br/>(Python + uv)"]

    subgraph azure["Grupo de recursos del entorno"]
        subgraph foundry["Microsoft Foundry"]
            agent["Agente de Foundry<br/>(demo 1, Terraform)"]
            model["Despliegue gpt-5-mini"]
        end
        subgraph apim["Azure API Management v2"]
            mcpapi["Proxy MCP de Microsoft Learn<br/>(demos 1 y 2)"]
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
    presenter -- "2. Alternativa: clave MCP" --> mcpapi
    presenter -- "3. Clave de suscripción" --> a2aapi --> glossary
    glossary -- "Identidad administrada" --> model
    apim --> appi
    aigw -.->|OTLP opcional| appi
```

## Arranque rápido

Prepara un entorno DEV aislado con la [guía de la demo](docs/guia-demo.md). Terraform crea el agente de Foundry de la demo 1 y su conexión MCP a APIM. Una vez aprovisionada la capa `resources`, puedes comparar las dos rutas sin usar ese agente ni importar el agente A2A:

```powershell
uv sync --locked
uv run python -m demo.demo2_ai_gateway_mcp herramientas --mcp apim
uv run python -m demo.demo2_ai_gateway_mcp herramientas
uv run python -m demo.demo2_ai_gateway_mcp preguntar --mcp apim "Busca en Microsoft Learn qué es MCP."
uv run python -m demo.demo2_ai_gateway_mcp preguntar "Busca en Microsoft Learn qué es MCP."
```

APIM muestra los nombres originales de Learn; el gateway dedicado muestra las herramientas permitidas con el prefijo `learn_`. En las preguntas, comprueba los dos destinos impresos: el modelo siempre usa el alias en Azure AI Gateway y la herramienta pasa por el gateway seleccionado. La clave de suscripción no se imprime.

En `azd`, `AIGW_MODEL_TOKENS_PER_MINUTE` tiene por defecto `0`, que desactiva la política de límite de tokens del gateway sin cambiar la capacidad de Foundry. `AIGW_TOOL_REQUESTS_PER_MINUTE` tiene por defecto `3`; `0` desactiva el límite de peticiones MCP sin quitar el filtro IP. Los valores guardados en el entorno de `azd` prevalecen sobre los predeterminados. Ante un `429` con `Retry-After`, `preguntar` reintenta de forma limitada las operaciones de sesión y las búsquedas de Learn; `rafaga` muestra los rechazos sin reintentarlos.

## Estructura del repositorio

| Ruta | Contenido |
| :--- | :--- |
| [`azure.yaml`](azure.yaml) | Proyecto `azd` con dos capas Terraform, `backend` y `resources`, y el servicio `a2a-agent` |
| [`inf/backend/`](inf/backend/) | Capa 1: almacenamiento del estado remoto de Terraform, sin claves compartidas |
| [`inf/resources/`](inf/resources/) | Capa 2: Microsoft Foundry, API Management, Azure AI Gateway, Azure Container Apps, Log Analytics y Application Insights |
| [`src/demo/`](src/demo/) | Scripts de las tres demos |
| [`src/a2a_agent/`](src/a2a_agent/) | Agente A2A de la demo 3 y su `Dockerfile` |
| [`docs/guia-demo.md`](docs/guia-demo.md) | Aprovisionamiento, pasos en los portales, comprobaciones y limpieza |
| [Presentación en PDF](docs/azure-cloud-lab-2026--ni-un-agente-sin-pasar-por-recepcion%20-%20v1.0.pdf) | Diapositivas de la sesión |

## Coste y limpieza

APIM Basic v2, los tokens del modelo, los registros y los contenedores pueden generar costes. El [anuncio de precios de Azure AI Gateway](https://techcommunity.microsoft.com/blog/integrationsonazureblog/azure-ai-gateway-is-now-generally-available-ship-faster-stay-in-control/4572644) distingue las peticiones del gateway del consumo del modelo; una franquicia de peticiones no hace gratuita la demo. Al terminar, comprueba que tienes seleccionado tu entorno DEV y elimínalo:

```powershell
azd down
```

`azd down` elimina las capas en orden inverso a su creación: primero `resources` y después `backend`. Borra también lo que se creó en los portales dentro del grupo de recursos, como las APIs de API Management, y la configuración de los providers purga los recursos con borrado temporal para que puedas volver a crear el entorno con los mismos nombres.
