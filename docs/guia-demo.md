# Guía de la demo

Pasos para preparar y ejecutar las tres demos de «Ni un agente sin pasar por Recepción». Terraform crea dos recursos distintos: APIM publica el MCP de Microsoft Learn y recibe tráfico A2A; Azure AI Gateway publica el modelo y un MCP federado. **Portal** indica los pasos que se hacen en directo. Consulta el [anuncio de Ignite](https://techcommunity.microsoft.com/blog/integrationsonazureblog/azure-ai-gateway-is-now-generally-available-ship-faster-stay-in-control/4572644) y la [comparativa de los dos servicios](https://learn.microsoft.com/azure/ai-gateway/compare-api-management-service).

## Requisitos

| Herramienta | Comprobación |
| :--- | :--- |
| Terraform 1.16.5 o posterior, que `azd` ejecuta por debajo | `terraform version` |
| Azure CLI 2.91.0 o posterior, con sesión iniciada en la suscripción | `az account show` |
| Azure Developer CLI 1.36.0 o posterior | `azd version` |
| Python 3.11 a 3.13 y uv 0.10 o posterior | `uv --version` |

Todo se levanta con la Azure Developer CLI: [`azure.yaml`](../azure.yaml) referencia las dos capas de Terraform (`backend` y `resources`) y el servicio `a2a-agent`, y `azd` aplica Terraform con los valores del entorno. No lances `terraform` a mano.

Tu identidad necesita el rol Owner, o Contributor más Role Based Access Control Administrator, en la suscripción: el despliegue asigna roles a las identidades administradas y a ti mismo.

Usa una suscripción y un entorno DEV autorizados. `swedencentral` admite Azure AI Gateway; comprueba por separado la disponibilidad y la cuota del modelo de Foundry. Tu identidad necesita poder leer las claves de las suscripciones de APIM (`listSecrets`): Terraform copia la de `learn-mcp-client` en la conexión de Foundry de la demo 1, y los ejemplos las leen al ejecutarse. Para el gateway dedicado, Terraform te asigna `AI Gateway User` en el workspace `default`; el gateway llama a Foundry con su propia identidad administrada.

El modelo predeterminado es `gpt-5-mini` versión `2025-08-07`, con despliegue `GlobalStandard` y una capacidad de 500.000 tokens por minuto (TPM); por defecto, Azure AI Gateway aplica ese mismo límite a cada identidad. Microsoft lo incluye en [Tier 0](https://learn.microsoft.com/azure/foundry/openai/quotas-limits) con una cuota predeterminada de 500.000 TPM, así que un entorno con los valores predeterminados consume toda la cuota predeterminada del modelo en la suscripción y la región; la misma tabla incluye `gpt-4.1-mini`, `o4-mini` y el modelo de embeddings `text-embedding-3-small`. La cuota real se comparte por suscripción, región, modelo y tipo de despliegue: comprueba la disponible en **Foundry › Manage › Quota** antes de aprovisionar. `GlobalStandard` puede procesar inferencias fuera de la región del recurso.

## Antes de la sesión

### 1. Despliega la infraestructura

Configura el entorno con tus valores. Si ya existe, usa `azd env select` con su nombre en lugar de `azd env new`.

```powershell
$tenantId = Read-Host "Tenant ID"
$subscriptionId = Read-Host "Azure subscription ID"
$environmentId = Read-Host "Unique DEV environment ID (2-10 lowercase letters or digits)"
azd config set auth.useAzCliAuth true
az login --tenant $tenantId
az account set --subscription $subscriptionId
azd env new $environmentId
azd env set AZURE_SUBSCRIPTION_ID $subscriptionId
azd env set AZURE_LOCATION swedencentral
azd env set APIM_PUBLISHER_EMAIL (Read-Host "APIM publisher email")
```

Si faltan proveedores de recursos, previsualiza y solicita su registro en la suscripción DEV. El script necesita Azure CLI autenticada y permisos `*/register/action` en la suscripción; no cambia la suscripción activa.

```powershell
./scripts/register-resource-providers.ps1 -SubscriptionId $subscriptionId -WhatIf
./scripts/register-resource-providers.ps1 -SubscriptionId $subscriptionId
```

El registro es asíncrono: `Registered` significa completado y `Registering` que sigue en curso. Puedes repetir el script para consultar los estados sin volver a registrar los proveedores que ya están registrados o en curso. El registro no garantiza cuota ni disponibilidad del modelo en la región. Consulta la [documentación de proveedores de recursos](https://learn.microsoft.com/azure/azure-resource-manager/management/resource-providers-and-types).

Revisa el plan de la capa de estado:

```powershell
azd provision backend --preview
```

Revisa el plan de `backend`. Si solo afecta a tu entorno, crea el almacenamiento del estado y revisa el plan de recursos:

```powershell
azd provision backend
azd provision resources --preview
```

Si actualizas un entorno existente, revisa las sustituciones propuestas para el despliegue de modelo y los recursos que dependen de él. Si creaste el agente de la demo 1 en el portal con una versión anterior de esta guía, Terraform no lo modifica: crea `learn-mcp-agent` y su conexión, y `FOUNDRY_AGENT_NAME` pasa a apuntar a ese agente. Puedes eliminar en Foundry el agente y la conexión anteriores. En el primer aprovisionamiento, la creación del agente puede esperar unos minutos a que se propague tu rol Foundry User.

Cuando hayas comprobado los recursos, permisos y costes del segundo plan, aprovisiona la capa, despliega el agente A2A e instala los ejemplos:

```powershell
azd provision resources
azd deploy
uv sync --locked
```

La capa `resources` crea:

- Microsoft Foundry con un proyecto, el despliegue del modelo, la conexión MCP `learn-mcp-apim` y el agente `learn-mcp-agent` de la demo 1.
- API Management Basic v2 con el proxy `learn-mcp`, su suscripción `learn-mcp-client` limitada a esa API, registros de diagnóstico y una suscripción distinta para A2A.
- Azure AI Gateway con el modelo detrás del alias `chat` y el servidor MCP federado `learn`, que publica solo dos herramientas de solo lectura del servidor MCP de Microsoft Learn.
- Azure Container Apps con el agente A2A, que `azd deploy` construye en el registro de contenedores, sin Docker en tu equipo.

Comprueba que el agente A2A responde llamándolo directamente:

```powershell
uv run python -m demo.demo3_a2a preguntar --directo "¿Qué es un token?"
```

### 2. Comprueba las dos rutas MCP

Consulta los endpoints del entorno y solicita `tools/list` por cada uno. Esta comprobación no llama al modelo:

```powershell
azd env get-value APIM_MCP_URL
azd env get-value AI_GATEWAY_MCP_URL
uv run python -m demo.demo2_ai_gateway_mcp herramientas --mcp apim
uv run python -m demo.demo2_ai_gateway_mcp herramientas --mcp ai-gateway
```

En APIM, la ruta termina en `/learn-mcp/mcp` y devuelve nombres como `microsoft_docs_search`. En Azure AI Gateway, el MCP federado predeterminado termina en `/default/toolservers/learn/mcp` y publica `learn_microsoft_docs_search` y `learn_microsoft_code_sample_search`. Si falla APIM, distingue un error de ARM al leer la clave de un `401` al llamar al proxy. Si el gateway dedicado responde `403`, comprueba el rol en `default`, su propagación y el filtro de IP del servidor.

El SDK usa `https://ai.gateway.azure.com/.default`: con tu sesión de Azure CLI esto solicita un token para el [recurso de ejecución de AI Gateway](https://github.com/Azure/aigateway/blob/main/skills/use-ai-gateway/references/authentication.md), no para ARM ni para Foundry. La clave de APIM no sirve para el modelo.

### 3. Comprueba el agente de la demo 1

Terraform crea en el proyecto de Foundry la conexión `learn-mcp-apim` y el agente `learn-mcp-agent`, así que este paso no necesita el portal:

- La conexión apunta al valor completo de `APIM_MCP_URL`, no a la URL pública de Learn: [Foundry ya no crea la ruta ni reescribe la URL](https://learn.microsoft.com/azure/foundry/agents/how-to/tools/governance). Usa [autenticación por clave](https://learn.microsoft.com/azure/foundry/agents/how-to/mcp-authentication) con la cabecera `Ocp-Apim-Subscription-Key` y la clave primaria de `learn-mcp-client`. Terraform lee la clave con tu identidad al aprovisionar y solo la escribe en la conexión: no queda en el estado de Terraform, en `azd` ni en Git.
- El agente usa el despliegue del modelo y esa conexión, no pide aprobación para las llamadas a la herramienta y tiene estas instrucciones: «Responde en español y busca siempre en Microsoft Learn antes de responder». Para cambiarlas, edita `aif_agent` en [`inf/resources/variables.tf`](../inf/resources/variables.tf) y vuelve a aprovisionar, en lugar de usar el portal.

`azd provision resources` guarda el nombre del agente en `FOUNDRY_AGENT_NAME`. Comprueba la ruta:

```powershell
azd env get-value FOUNDRY_AGENT_NAME
uv run python -m demo.demo1_foundry_mcp revisar
```

`revisar` debe indicar «Pasa por API Management». Si la ruta no coincide o falta la herramienta, termina con error; vuelve a ejecutar `azd provision resources` antes de probar las políticas.

Si regeneras la clave de `learn-mcp-client`, la conexión conserva la anterior porque Terraform no detecta el cambio. Elimina la conexión `learn-mcp-apim` en Foundry y ejecuta `azd provision resources` para crearla con la clave nueva. Foundry guarda las credenciales en caché unos dos minutos.

### 4. Configura la telemetría de Azure AI Gateway (Portal, demo 2)

En el [portal de Azure AI Gateway](https://ai.gateway.azure.com), abre el gateway `aigw-<id-entorno>-…`, ve a **Monitoring › Configure telemetry** y envía la telemetría al Application Insights del entorno (`appi-…`). El asistente puede pedirte un Azure Monitor workspace y una regla de recopilación de datos; créalos en el grupo de recursos del entorno para que `azd down` los elimine.

### 5. Abre las pestañas

Portal de Foundry, Azure portal con API Management, portal de Azure AI Gateway (**Catalog** y **Monitoring**), Application Insights y un terminal en la raíz del repositorio. Como plan B, ten capturas de cada paso.

## Demo 1: gobernar un servidor MCP desde Foundry

### Qué se quiere explicar en la demo 1

Un agente de Foundry que usa herramientas MCP habla con servidores externos, y nadie revisa esas llamadas si van directas. API Management actúa como recepción: el agente no llama a Microsoft Learn, sino a una ruta de APIM que valida la suscripción, elimina las credenciales antes de reenviar y aplica las reglas de la organización.

El mensaje clave es que la gobernanza vive en el gateway, no en el agente ni en el servidor MCP. Las reglas se cambian en caliente desde el portal de Azure, y ni el agente ni Learn cambian. Además, Foundry ya no crea esa ruta ni reescribe la URL por ti: la herramienta tiene que apuntar explícitamente al endpoint de APIM, y aquí lo hace Terraform con la conexión `learn-mcp-apim`.

### Qué se demuestra en la demo 1

| Paso | Qué demuestra |
| :--- | :--- |
| 1 | La herramienta del agente apunta a `APIM_MCP_URL` y el agente responde con datos de Learn obtenidos a través de APIM |
| 2 | Las reglas se añaden en la política de la API, en directo, sin volver a desplegar el agente |
| 3 | Desde tu equipo, una ráfaga de `tools/call` directos a APIM muestra los códigos HTTP reales con la misma suscripción del agente, sin esperar al modelo |
| 4 | Un filtro de IP bloquea al agente con un `403`, igual que a cualquier otro cliente de la API |
| 5 | APIM centraliza las métricas por código de respuesta, pero no ve lo que pasa dentro de la herramienta |

### Pasos de la demo 1

1. Enseña en Foundry la conexión de la herramienta al endpoint MCP de APIM. En el terminal:

   ```powershell
   uv run python -m demo.demo1_foundry_mcp revisar
   uv run python -m demo.demo1_foundry_mcp preguntar
   ```

2. **Portal.** En **APIs › MCP servers › Microsoft Learn MCP › Policies**, abre el editor XML. Dentro de `<inbound>`, sustituye el límite anterior (o el `<choose>` que limitaba todos los `POST`) por este bloque. Si no había límite, añádelo después de `<base />`. Deja las reglas que eliminan credenciales fuera del `<choose>` y guarda:

   ```xml
   <choose>
      <when condition='@(context.Request.Method == "POST" &&
         (string)context.Request.Body.As<JObject>(preserveContent: true)["method"] == "tools/call")'>
         <rate-limit-by-key calls="5" renewal-period="60" counter-key="@(context.Subscription.Id)" />
      </when>
   </choose>
   ```

   Para explicarlo en directo: «Hemos configurado un ritmo de cinco llamadas a herramientas por minuto para esta suscripción. APIM frena las ráfagas; no cuenta hasta cinco para cerrar el paso hasta el minuto siguiente».

   El límite solo se aplica a `tools/call`. Los `POST` de `initialize`, `notifications/initialized` y `tools/list`, así como los `GET` y `DELETE`, quedan fuera. `preserveContent: true` permite leer el método sin consumir el cuerpo que se reenvía a Learn. Terraform conserva los cambios de política que haces en directo.

3. Prueba el límite sin llamar al modelo. Deja `learn-mcp-client` al menos 60 segundos sin tráfico de herramientas y comprueba que no sigue activo el filtro IP del paso 4. Desde la raíz del repositorio, envía seis búsquedas idénticas en una sola sesión MCP a `APIM_MCP_URL`:

   ```powershell
   uv run python -m demo.demo1_foundry_mcp rafaga --veces 6
   ```

   Lee los códigos que aparecen, sin anunciar de antemano qué fila mostrará el `429`. En Basic v2, la capacidad inicial es de cinco llamadas y se recupera a razón de una cada 12 segundos. Además, [Microsoft documenta que el límite distribuido no es exacto](https://learn.microsoft.com/azure/api-management/api-management-sample-flexible-throttling#rate-limits). En el laboratorio pasaron seis llamadas en cuatro segundos: la recarga por sí sola no explica ese resultado, ni esa ráfaga establece que el límite sea seis.

   Si las seis devuelven `200`, di «En esta ráfaga han pasado las seis; no hemos observado un rechazo». Para enseñar que la regla se ejecuta, [traza un `tools/call` en APIM](https://learn.microsoft.com/azure/api-management/api-management-howto-api-inspector) y busca `choose` con valor `true` seguido de `rate-limit-by-key` en `inbound`. Si aparece un `429`, muestra `Retry-After` si está presente. Para atribuir el rechazo a APIM y no al backend, contrasta su hora con `ResponseCode == 429` y `LastErrorReason == "RateLimitExceeded"` en **Monitoring › Logs**.

   Antes de aplicar el filtro de IP, ejecuta `uv run python -m demo.demo2_ai_gateway_mcp herramientas --mcp apim`. Debe poder inicializar la sesión y listar las herramientas con la misma suscripción incluso si `tools/call` acaba de recibir un `429`.

4. **Portal.** En Azure portal, abre tu instancia de API Management y ve a **APIs › MCP servers › Microsoft Learn MCP › Policies**. Estás editando la política de esa API, no la política global del servicio. En el editor de políticas, abre la vista de código y localiza `<inbound>`. Añade el filtro justo después de `<base />` y antes de las reglas existentes `set-header` y `rate-limit-by-key`. No reemplaces el documento ni elimines esas reglas: el filtro solo debe bloquear la petición antes de que llegue a Learn. Este rango de documentación (RFC 5737) no incluye direcciones IP reales, así que APIM debe rechazar las llamadas con `403`. Al pasar por Foundry, ese error de la herramienta puede aparecer como HTTP `400` (`A user error occurred while executing a tool call`). En **Monitoring › Logs** de APIM, el registro esperado muestra `ResponseCode` `403` y `LastErrorMessage` `Caller IP address is not allowed. Access denied.`:

   ```xml
   <ip-filter action="allow">
       <address-range from="203.0.113.0" to="203.0.113.255" />
   </ip-filter>
   ```

   Guarda el filtro y ejecuta `uv run python -m demo.demo1_foundry_mcp rafaga --agente --veces 1`. Si ves `Foundry HTTP 400 · tool_user_error`, puedes afirmar que falló la llamada a la herramienta, no que APIM devolvió `403`. El `request_id`, cuando aparece, identifica la petición de Foundry; no lo uses como si fuera el `CorrelationId` de APIM. Para confirmar el filtro de IP, busca en el gateway una petición de `learn-mcp-client` a la hora del intento con `ResponseCode == 403` y el mensaje de IP denegada:

   ```kusto
   ApiManagementGatewayLogs
   | where TimeGenerated > ago(15m)
   | where ApiId contains "learn-mcp" or Url contains "/learn-mcp/mcp"
   | where ResponseCode == 403
   | project TimeGenerated, ApiId, ApimSubscriptionId, ResponseCode, LastErrorSource, LastErrorMessage
   | order by TimeGenerated desc
   ```

5. **Portal.** En la misma política, elimina únicamente el bloque `<ip-filter>...</ip-filter>` y guarda los cambios; conserva el límite de llamadas y las reglas `set-header`. Así se restablece el acceso antes de enseñar las métricas por código de respuesta en API Management. Recuerda que el gateway no ve lo que ocurre dentro de la herramienta: eso está en los registros del servidor MCP.

## Demo 2: MCP federado en Azure AI Gateway

### Qué se quiere explicar en la demo 2

Azure AI Gateway es un servicio dedicado que gobierna a la vez el modelo y las herramientas de un agente. El agente no conoce el despliegue de Foundry ni el servidor MCP real: pide el modelo por su alias `chat` y usa un servidor MCP federado, `learn`, que añade un espacio de nombres y solo publica las herramientas permitidas.

El mensaje clave es que la gobernanza se declara como código y se aplica por identidad. Terraform define el catálogo, los límites y el filtro de IP, y el agente se autentica con su token de Microsoft Entra ID, sin claves. Frente a la demo 1, aquí no se edita ninguna política en el portal: los cambios pasan por `azd provision`.

### Qué se demuestra en la demo 2

| Paso | Qué demuestra |
| :--- | :--- |
| 1 | El modelo, el alias y el servidor MCP son configuración declarativa creada por Terraform |
| 2 | El gateway filtra el catálogo: Learn publica tres herramientas y el agente solo ve las dos permitidas, con el prefijo `learn_` |
| 3 | El modelo y las herramientas pasan por el mismo gateway con la identidad de quien pregunta, sin claves |
| 4 | El servidor de herramientas limita las peticiones por identidad y responde `429` al superar el límite |
| 5 | El filtro de IP se cambia como código, con `azd provision`, y bloquea con un `403` |
| 6 | **Monitoring** muestra en un solo sitio el estado, los tokens y el backend de cada llamada |
| Variante | Los dos servicios se complementan: el modelo pasa por Azure AI Gateway y la herramienta por APIM, y cada uno aplica sus propias reglas |

### Pasos de la demo 2

1. En el portal de Azure AI Gateway, enseña en **Catalog** el modelo, el alias `chat` y el servidor MCP `learn`, con su espacio de nombres y la lista de herramientas permitidas. Todo lo creó Terraform, en [`inf/resources/modules/aigw`](../inf/resources/modules/aigw/main.tf).
2. Lista lo que ve el agente: solo las herramientas permitidas, con el prefijo `learn_`:

   ```powershell
   uv run python -m demo.demo2_ai_gateway_mcp herramientas
   ```

3. Pregunta al agente de Microsoft Agent Framework. Modelo y herramientas pasan por el gateway con tu token de Microsoft Entra ID, sin claves:

   ```powershell
   uv run python -m demo.demo2_ai_gateway_mcp preguntar "¿Qué es un servidor MCP en Azure API Management?"
   ```

   Cuando está activo, el límite también cuenta mensajes de la sesión MCP, como `initialize` y `ping`. Si el gateway responde `429`,
   `preguntar` espera el `Retry-After` y reintenta hasta tres veces las operaciones de sesión y las dos búsquedas de
   Learn. La ráfaga del paso siguiente muestra los `429` sin reintentarlos.

4. Para demostrar el límite de peticiones, configúralo en cinco por minuto e identidad y revisa el plan antes de aprovisionar:

   ```powershell
   azd env set AIGW_TOOL_REQUESTS_PER_MINUTE 5
   azd provision resources --preview
   azd provision resources
   ```

   Después, provoca el límite:

   ```powershell
   uv run python -m demo.demo2_ai_gateway_mcp rafaga --veces 8
   ```

5. Opcional: activa el filtro por IP con un rango que no incluye la tuya, vuelve a aprovisionar y repite para ver el `403`. Déjalo vacío para quitarlo:

   ```powershell
   azd env set AIGW_ALLOWED_CALLER_CIDRS 203.0.113.0/24
   azd provision resources
   uv run python -m demo.demo2_ai_gateway_mcp herramientas
   azd env set AIGW_ALLOWED_CALLER_CIDRS ""
   azd provision resources
   ```

6. **Portal.** Abre el [portal de Azure AI Gateway](https://ai.gateway.azure.com), inicia sesión y selecciona el gateway `aigw-<id-entorno>-…` de tu entorno. En el menú del gateway, selecciona **Monitoring** y elige un intervalo de tiempo que incluya las llamadas de la demo.

   En **Models** enseña las peticiones del modelo y el consumo de tokens; en **Tools**, las llamadas al servidor MCP. En **Traces**, abre una petición para mostrar su estado, el alias y el modelo backend que la atendió. Para que el panel muestre datos, configura antes Application Insights como destino de métricas, registros y trazas, como se indica en el paso 4 de preparación, y asegúrate de tener permisos de lectura sobre esos datos. Si no aparecen llamadas, comprueba el intervalo de tiempo, la configuración de las señales y el posible retraso de ingesta. Consulta [cómo inspeccionar peticiones y uso](https://ai.gateway.azure.com/docs/observability/inspect-requests).

Para mostrar los dos servicios en una misma pregunta, quita primero el filtro de bloqueo de APIM de la demo 1 y ejecuta:

```powershell
uv run python -m demo.demo2_ai_gateway_mcp preguntar --mcp apim "Busca en Microsoft Learn qué es un servidor MCP."
```

El terminal muestra el alias de modelo en Azure AI Gateway y el endpoint MCP de APIM. Comprueba la llamada de herramienta en los registros de APIM y la inferencia en **Monitoring** del gateway dedicado si configuraste la telemetría. El filtro y el límite de peticiones del MCP federado no intervienen en esta variante; el límite de tokens del modelo sí.

Para ajustar el límite de la ráfaga antes de la sesión, configura `AIGW_TOOL_REQUESTS_PER_MINUTE` en el entorno de `azd`. El valor predeterminado es `0`, que desactiva la política de límite de peticiones sin desactivar el filtro de IP; un valor positivo aplica ese límite. El valor guardado en el entorno de `azd` tiene prioridad sobre el predeterminado de Terraform. Revisa `azd provision resources --preview` antes de aplicar cambios de límites o de IP.

Para desactivar la política de límite de tokens por identidad del modelo en Azure AI Gateway, configura `AIGW_MODEL_TOKENS_PER_MINUTE` a `0` y revisa `azd provision resources --preview` antes de aprovisionar. Un valor positivo aplica la política con ese límite; el valor predeterminado es `500000`. Desactivar esta política no elimina la capacidad ni los límites del despliegue de Foundry.

## Demo 3: publicar un agente A2A detrás de API Management

### Qué se quiere explicar en la demo 3

Los agentes también se llaman entre sí, y con el protocolo A2A (Agent2Agent) cada agente se describe en una tarjeta pública. Un agente publicado tal cual queda abierto: cualquiera que conozca su URL puede llamarlo, sin control de acceso, límites ni trazabilidad común.

El mensaje clave es que un agente se publica como cualquier otra API. API Management importa el agente desde su tarjeta, publica una tarjeta propia que apunta al gateway y le aplica suscripciones, límites y observabilidad, sin cambiar el código del agente que se ejecuta en Azure Container Apps.

### Qué se demuestra en la demo 3

| Paso | Qué demuestra |
| :--- | :--- |
| 1 | El agente se describe a sí mismo con su tarjeta y es accesible directamente en Azure Container Apps |
| 2 | API Management entiende A2A y crea la API a partir de la tarjeta del agente |
| 3 | El acceso al agente pasa a requerir una suscripción de API Management |
| 4 | Comprueba las URL previstas del agente publicado para los pasos siguientes |
| 5 | Los clientes descubren el agente gobernado: la tarjeta de API Management apunta al gateway, usa JSON-RPC y anuncia la clave de suscripción |
| 6 | Con clave, el agente responde; sin clave, API Management lo rechaza con un `401` antes de llegar al agente |
| 7 | API Management limita las llamadas por suscripción, y Application Insights traza la llamada de extremo a extremo con el `gen_ai.agent.id` del agente |

### Pasos de la demo 3

1. Enseña la tarjeta del agente tal y como la sirve Azure Container Apps:

   ```powershell
   azd env get-value A2A_AGENT_CARD_URL
   ```

2. **Portal.** En Azure portal, abre API Management y ve a **APIs › + Add API › A2A Agent**. Pega la URL de la tarjeta y pulsa **Next**. Comprueba la **Runtime URL** y el **Agent ID**, pon como nombre `Glosario de la recepción` y como ruta base `glosario-de-la-recepcion`, y pulsa **Create**.
3. **Portal.** En **Settings › Subscription**, activa **Subscription required**.
4. Comprueba las URL que Terraform ha guardado en el entorno de `azd`. Son las previstas para la ruta base `glosario-de-la-recepcion`, no una confirmación de que la API exista. Compáralas con **Base URL** y **Agent card URL** en **Overview** de la API antes de continuar:

   ```powershell
   azd env get-value APIM_A2A_URL
   azd env get-value APIM_A2A_AGENT_CARD_URL
   ```

   Si no coinciden, comprueba la ruta base y el gateway seleccionados en APIM. Si faltan las salidas en un entorno existente, revisa `azd provision resources --preview` y vuelve a aprovisionar la capa antes de continuar.

5. Compara las dos tarjetas: la de API Management apunta al gateway, usa JSON-RPC y pide la clave de suscripción:

   ```powershell
   uv run python -m demo.demo3_a2a tarjeta
   ```

6. Llama con clave y sin clave para ver el `401`. El script lee la clave con tu identidad en tiempo de ejecución; no la imprime ni la escribe en `azd`:

   ```powershell
   uv run python -m demo.demo3_a2a preguntar "¿Qué es un AI Gateway?"
   uv run python -m demo.demo3_a2a sin-clave
   ```

7. Opcional, **Portal**: en **A2A › Policies**, añade `<rate-limit-by-key calls="3" renewal-period="60" counter-key="@(context.Subscription.Id)" />` en `inbound` y lanza una ráfaga. Después, enseña la traza en Application Insights con el `gen_ai.agent.id` del agente:

   ```powershell
   uv run python -m demo.demo3_a2a rafaga --veces 5
   ```

## Pruebas locales

Puedes comprobar el enrutamiento y la separación de credenciales antes del despliegue, sin conectarte a Azure:

```powershell
uv run --locked python -m unittest discover -s tests -v
```

Estas pruebas no verifican la cuota del modelo, la propagación de roles ni las políticas desplegadas. Para eso, ejecuta las comprobaciones anteriores en tu entorno DEV.

## Limpieza

Comprueba que tienes seleccionado tu entorno DEV y elimínalo. Si reutilizaste una asociación de Foundry con APIM de una versión anterior del taller, desconéctala en Foundry antes de eliminar el entorno. El recorrido nuevo no necesita esa asociación.

```powershell
azd down
```

`azd down` elimina las capas en orden inverso: primero `resources` y después `backend`. Las APIs que creaste en API Management y lo que creó el asistente de telemetría están en el grupo de recursos del entorno, así que se eliminan con el resto.
