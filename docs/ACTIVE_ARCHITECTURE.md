# Arquitectura vigente de Danebo

**Estado:** 12 de diciembre de 2026, rama `main`. Revisado contra el código, no
contra planes.

**Este es el único documento de arquitectura del proyecto.** Lo leen humanos y
agentes. Si otro documento describe la arquitectura de otra forma, gana este.
Los contratos de detalle (corpus y pins, trazabilidad, ingesta, banderas) viven
en sus propios documentos y están enlazados en la sección 13. Los planes y los
informes fechados son historia.

Reemplaza a:

- `ARCHITECTURE.md` de la raíz (instantánea de cuando WhatsApp era el canal
  principal), retirado el 12 de diciembre de 2026;
- `docs/field_companion/TURN_PIPELINE.md`, absorbido en las secciones 4 a 7;
- las viñetas sobre `RetrieveAndGenerate` de la versión anterior de este
  archivo: esa ruta ya no atiende al técnico (sección 11).

---

## 1. En una página

Danebo es un **acompañante de diagnóstico** para técnicos de ascensores. El
técnico reporta una falla o hace una consulta desde la aplicación web, con
texto, dictado o foto. En cada turno Danebo entiende qué cambió, busca la
evidencia en el manual del equipo, responde citándolo y pide el dato que falta
para decidir el siguiente paso.

- **Canal:** aplicación web autenticada (Rails, Hotwire). WhatsApp está dormido.
- **Etapa:** MVP con cuentas piloto.
- **Forma:** un monolito Rails modular. Cada decisión de un turno tiene un solo
  dueño. **Los modelos proponen; Ruby valida y confirma.**
- **Modelos:** `claude-haiku-5-5` por la API de Anthropic para el intérprete,
  el generador y el localizador de páginas de códigos de falla;
  `claude-sonnet-5-5` para leer fotos de campo; Claude Batch para la ingesta.
- **Evidencia:** Knowledge Base de Bedrock (`Retrieve` híbrido sobre Aurora con
  pgvector, embeddings Titan v2), reordenada con Rerank de Bedrock
  (`cohere.rerank-v3-5:0`).
- **Estado del caso:** JSON del episodio activo (`Rag::ActiveEpisode`) dentro de
  `ConversationSession`, en PostgreSQL.

---

## 2. Estilo arquitectónico: qué es y qué no es

### 2.1 Lo que es

**Monolito modular por responsabilidad.** El último rediseño del acompañante
([DISENO_FIELD_COMPANION_20261119.md](field_companion/DISENO_FIELD_COMPANION_20261119.md),
pasos 0 a 8 cerrados entre el 24 y el 30 de noviembre de 2026) fijó estas reglas:

1. **Un dueño por decisión.** Comprensión, registro, estado, evidencia,
   razonamiento, decisión y publicación son módulos distintos (sección 4).
2. **El modelo propone, Ruby valida y confirma.** El intérprete y el generador
   devuelven propuestas con un esquema estricto. Ruby comprueba índices, citas y
   reglas fijas, y guarda una sola vez.
3. **Un único escritor del estado.** `Rag::AnswerContract` escribe el estado de
   cada comprobación. `Rag::CheckOutcome` es la vista de lectura que consumen el
   generador, `NextStep`, la voz y la traza.
4. **Persistencia atómica al cerrar el turno.** `FieldCases::CloseTurn` confirma
   juntos la respuesta, la pregunta pendiente y el estado. Dentro de la
   transacción no hay llamadas a modelos ni jobs.
5. **Sin llamadas nuevas a modelos para decidir.** `NextStep`,
   `DiagnosticFrame`, `CheckOutcome` y las guardas son código Ruby determinista.

### 2.2 Lo que no es: arquitectura hexagonal

**Danebo no está construido como arquitectura hexagonal (puertos y
adaptadores), y el último rediseño lo decidió así a propósito.** La opción O4
del diseño del 19 de noviembre («módulos o puertos y adaptadores, o un
`TurnPipeline` explícito») se descartó porque movía código sin corregir ninguna
falla observada y subía el costo de las pruebas. El mismo documento dice: «No
se agregan capas, puertos ni pipelines genéricos». El único «puerto» que
reconoce es `CheckOutcome`, como contrato entre interpretación y publicación.

Lo que sí tiene forma de adaptador hoy:

| Frontera | Implementación | Forma |
|---|---|---|
| Voz a texto | `SpeechToText::Client` con `GroqAdapter` (por defecto), `OpenAiAdapter`, `AmazonTranscribeAdapter` | Puerto y adaptadores reales; se elige con `STT_PROVIDER` |
| Intérprete | `Rag::InterpreterAnthropicClient`, `InterpreterAnthropicAdapter`, `InterpreterAnthropicTransport` | Cliente separado del dominio, inyectable en pruebas |
| Generador | `Rag::CompanionDirectAnswer` (proveedor `anthropic`; arma también la forma de Bedrock) | Proveedor encapsulado en la clase |
| Almacenamiento | `S3DocumentsService` | Servicio único para leer y escribir S3 |
| Knowledge Base | `BedrockRagService#retrieve_chunks` | Método dentro del orquestador (ver deuda, sección 12) |

El dominio (`Rag::*`) llama directamente a esos clientes. No hay una capa de
dominio aislada de Rails ni interfaces declaradas. Pasar a hexagonal sería un
proyecto aparte y hoy no está planificado.

---

## 3. Infraestructura de ejecución

| Pieza | Detalle |
|---|---|
| Servidor | Una EC2 `t3.medium` (2 núcleos, ~3,8 GB útiles), desplegada con Kamal y `kamal-proxy` (HTTPS, corte a 120 s) |
| Contenedor web | Thruster + Puma: 1 proceso, 5 hilos (`RAILS_MAX_THREADS=5`). Techo 1500 MiB y 1,5 CPU |
| Contenedor worker | Solid Queue (`bundle exec rake solid_queue:start`). Techo 2 GB y 1 CPU. Colas: `default`, `ingestion`, `bulk_ingestion`, `transcription` y otras en `config/queue.yml` |
| Base de la aplicación | RDS PostgreSQL: base principal más las de Solid Cache, Solid Queue y Solid Cable |
| Base de la Knowledge Base | Aurora PostgreSQL con pgvector, administrada por Bedrock. Es otra base |
| Archivos | S3: manuales, chunks (`bulk_chunks/`, lo único que indexa la KB), manifiestos (`document_manifests/`), fotos y audio retenidos |
| Proveedores externos | API de Anthropic (Haiku 5.5, Sonnet 5.5, Batch), Bedrock (Retrieve, Rerank, Titan), Groq (dictado) |
| Voz de salida | `speechSynthesis` del navegador; no hay síntesis en el servidor |

El turno de texto no se encola: ocupa un hilo de Puma y espera a los
proveedores. La foto, la ingesta y la transcripción sí van al worker.
`config/deploy.yml` está fuera de git: revisa sus valores antes de desplegar.
Operación y arranque: [PRODUCTION.md](PRODUCTION.md).

---

## 4. Módulos del acompañante y sus dueños

| Módulo | Dueño | Es dueño de | No hace |
|---|---|---|---|
| Admisión | `FieldCases::AdmitTurn`, `FieldCases::Guard` | Clave del envío, bloqueo del caso, cuenta y técnico dueños | No interpreta |
| Comprensión | `Rag::TurnInterpreter` (Haiku 5.5) con `Rag::NumberedPerception` y `Rag::TurnPerception` | Qué dijo el técnico: movimiento, identidades, observaciones, comprobaciones, respuestas a lo pendiente, estado del síntoma, búsqueda | No ve el manual ni elige la pregunta |
| Identidad | `Rag::DocumentIdentityCatalog`, `Rag::DocumentIdentityScope` | Qué documentos son del equipo; si la identidad es conocida | No interpreta el texto |
| Ruta | `Rag::RoutePolicy` | Responder, aclarar, cerrar o declarar no disponible; si se busca | — |
| Registro | `Rag::AnswerContract` | Único escritor del estado de cada comprobación | No interpreta |
| Estado | `Rag::ActiveEpisode`, `Rag::EpisodeDelta`, `Rag::CheckOutcome`, `Rag::DiagnosticFrame` | Caso activo, comprobación abierta, requeridas, aplazadas, no verificadas, marco diagnóstico | `CheckOutcome` no escribe |
| Evidencia | `BedrockRagService` (`Retrieve`), `Rag::CompanionCandidateOrder` (Rerank), `Rag::FaultCodeRetrieval`, `Rag::FaultCodePageLocator` + `Rag::FaultCodePageIndex`, `Rag::ActivePhotoContext` | Pasajes del manual; la página donde una etiqueta reportada encabeza su fila | No interpreta |
| Razonamiento | `Rag::CompanionDirectAnswer` (Haiku 5.5) | Texto citado y propuesta del siguiente paso | No escribe estado |
| Respaldo | `Rag::CompanionClaimBacking` | Quita o reasigna oraciones cuya cita no está en la fuente | No decide continuidad |
| Publicación | `Rag::CompanionTurnPublication` (R1–R5) y `after_guards` en `RagQueryConcern` | Aceptar, rescatar o reemplazar el borrador | No decide la pregunta |
| Decisión | `Rag::NextStep`, `Rag::FollowupQuestion` | La única pregunta que se publica y queda pendiente | No llama modelos |
| Cierre | `FieldCases::TextTurn#complete`, `FieldCases::CloseTurn`, `FieldCases::SpokenAnswer` | Persistencia atómica y texto hablado | — |
| Voz | `app/javascript/rag/spoken_voice.js`, `rag_chat_controller.js` | Pronunciación de etiquetas, medidas y siglas | — |

Invariantes del rediseño, con pruebas: la pregunta publicada es la que queda
guardada (I1); nada se asienta sin fragmento del técnico (I2) ni en una
comprobación de otro sujeto (I3); cambiar de pregunta con una requerida abierta
exige aplazarla con motivo y respaldo (I4); una comprobación de seguridad nunca
se aplaza (I5); solo se cierra con el síntoma resuelto en prueba y sin
comprobaciones de seguridad requeridas (I6). Detalle en la sección 3.6 del
diseño del 19 de noviembre.

---

## 5. Un turno de texto, en orden

Entrada: `POST /rag/ask` (`RagController#ask`).

1. **Admisión.** `FieldCases::AdmitTurn` registra el envío bajo el bloqueo del
   caso. `FieldCases::TextTurn#context` entrega una copia privada de la sesión
   (`FieldCases::TurnContext`): nada es visible para otra petición hasta el
   cierre.
2. **Comprensión y estado.** `ConversationSession#record_user_turn!` llama a
   `Rag::TurnInterpreter` (una llamada, más una de reparación solo si la salida
   no cumple el esquema), aplica la percepción numerada, `Rag::RoutePolicy` y
   `Rag::CheckOutcome`, y actualiza el episodio.
3. **Consulta.** `RagQueryConcern#execute_rag_query` llama a
   `BedrockRagService#query`, que entra por `document_identity_scope_result`:
   - identidad y alcance (`DocumentIdentityScope`);
   - un `Retrieve` centrado en el síntoma, más el del código de falla si se
     reportó uno (`FaultCodeRetrieval`), más el localizador de página
     (`FaultCodePageLocator`, Haiku 5.5, solo sobre documentos que el catálogo
     prueba);
   - reordenamiento con Rerank y armado de las fuentes numeradas;
   - generación (`CompanionDirectAnswer`, pensamiento adaptativo, tope de
     8000 tokens);
   - respaldo de citas y publicación (`CompanionClaimBacking`,
     `CompanionTurnPublication`);
   - decisión de la pregunta (`publish_next_step!` con `Rag::NextStep`).
4. **Guardas finales.** `RagQueryConcern` vuelve a leer el texto final con
   `CompanionTurnPublication.after_guards`.
5. **Cierre.** `FieldCases::TextTurn#complete` prepara el texto hablado
   (`SpokenAnswer`) y `FieldCases::CloseTurn` confirma respuesta, pendiente,
   citas y revisión del caso.

Llamadas a modelos por turno de texto: intérprete 1 (+1 de reparación),
localizador 0–1, generador 1. `Retrieve`: 1–3. Rerank: 0–1.

### Turno de foto

`FieldCases::PhotoTurn` guarda la foto antes de admitirla y encola
`FieldPhotoAnalysisJob`. El job la lee con Sonnet 5.5
(`FieldPhotoAnalysisService`); si la foto llega con una pregunta, consulta el
manual con un `Retrieve` y genera la respuesta. La pregunta siguiente la decide
el mismo `Rag::NextStep`. La respuesta vuelve al navegador por Solid Cable. La foto nunca entra a la Knowledge
Base. Sus bytes se retienen en S3 un tiempo acotado
(`FIELD_PHOTO_RETENTION_DAYS`, 90 días por defecto) para volver a leerla si se pregunta de nuevo; no
hay caché de diagnósticos.

### Dictado

`POST /field_cases/transcribe` (`FieldCases::Transcribe`) pasa el audio por
`SpeechToText::Client` (Groq por defecto, máximo 45 s). El texto corregido
entra por el mismo turno de texto.

---

## 6. Contrato de publicación

| Regla | Rechaza |
|---|---|
| R1 | Un número de cita inexistente o no citable |
| R2 | Una cita que no está en su fuente, o una cita del técnico que no coincide |
| R3 | Una oración sin cita que atribuye algo al manual o al fabricante (no cuentan la introducción de una lista, un aviso de ausencia ni un límite condicional) |
| R4 | Una generación truncada (`max_tokens`) |
| R5 | Un borrador vacío o con marcador; una afirmación técnica sin cita; un valor de la guía que no está en las fuentes; una cita eliminada |

- Toda afirmación técnica que lee el técnico está respaldada por una cita de una
  fuente citada, o es lo que el propio técnico reportó.
- Una pregunta no afirma nada: no es una afirmación sin cita.
- Un borrador rechazado solo por una cita faltante, o vaciado por el respaldo,
  publica la pregunta decidida, no la línea de abstención.
- La abstención («No pude preparar una orientación fiable…») es para un
  borrador sin nada publicable. Verla en una traza con evidencia presente es un
  defecto que se rastrea.
- Identificadores, códigos, lecturas y unidades se citan tal como los
  escribieron el manual o el técnico.

---

## 7. Observabilidad y dónde divergieron las trazas

Cada capa deja un evento de captura (`Rag::ValidationCapture` en local y en los
replays; `FieldCompanionTrace` y `bin/pilot_metrics` en producción). Una captura
se lee en este orden; el primer evento con contenido incorrecto señala la capa
que hay que corregir:

`interpreter_raw` → `perception_applied` → `route_decision` → `check_outcome`
→ `fault_code_pages` / `retrieval_policy` → `generator_evidence` →
`companion_direct` (razonamiento, texto, `stop_reason`) →
`companion_claim_backing` → `companion_publication` → `companion_followup` →
`published_answer`.

| Lo que vio el técnico | Primera divergencia | Capa |
|---|---|---|
| «La identidad de este equipo no está confirmada» con el variador nombrado | El intérprete sugirió «modelo» para la etiqueta del variador | Comprensión, Identidad |
| Búsqueda de un código que el técnico no dio como falla | Una segunda etiqueta se promovió a código de falla | Comprensión |
| «No encontré…» para un código que está en el listado | El índice de páginas solo nombraba los códigos de grupo | Evidencia |
| «No pude preparar una orientación fiable…» con evidencia | R5 leyó un nombre de modo o la pregunta añadida como afirmación sin cita; o el generador agotó el tope razonando | Publicación, Razonamiento |
| Falta la celda de prueba o una definición corta | La cita corta quedó sin la oración que nombra el código | Respaldo |
| La fila de otro código ofrecida como referencia | Guía del generador | Razonamiento |
| El cierre no cierra tras una prueba completa | El intérprete dejó la prueba incompleta o pidió verificar un identificador conocido | Comprensión, Estado |

Evidencia: `docs/evidence/field_companion_trace_post_deploy_2026-12-11/` y
`docs/evidence/field_companion_trace_2026-12-12/`. Contrato de trazabilidad:
[PILOT_TRACEABILITY.md](PILOT_TRACEABILITY.md).

---

## 8. Recuperación, corpus y pins

- **Sesión y caso.** `ConversationSession` es el espacio de trabajo: una fila por
  `(account_id, identifier, channel)`, con vencimiento móvil de 30 días. Un caso
  es el `ActiveEpisode` vivo (`episode_id`, ventana de 4 horas); varios casos se
  suceden en la misma fila. `expected_episode_id` impide que una respuesta o
  foto tardía escriba en otro caso.
- **Pins.** En la web viven en `document_focus`. Un pin es el foco de esa sesión,
  nunca una propiedad del documento compartido. Un `Retrieve` sin resultados no
  lo suelta ni reabre el corpus abierto para esa sesión.
- **Corpus abierto.** Sin pin, `BedrockRagService#account_filter` combina los
  chunks del técnico, los de las cuentas del corpus compartido
  (`danebo-legacy`, `danebo-pilot-elevator`) sin fotos ni `manual_corpus=account`,
  y los de `manual_corpus=general`. `knowledge_scope` autoriza pins y
  sugerencias; no arma ese filtro.
- **Identidad del equipo.** Con el equipo conocido, un manual ajeno solo se
  nombra para decir que no es de este equipo. Con el equipo desconocido, un
  procedimiento análogo puede ofrecerse como referencia con manual, página y la
  aclaración de que no es la instrucción de este equipo.
- **`bulk_chunks/` es solo de ingesta.** Ningún derivado se escribe ahí. Toda
  escritura directa en ese prefijo invalida la caché de
  `Rag::SectionNeighborExpander` (`S3DocumentsService` lo hace solo).
- **Manifiestos** de índice de contenidos en `document_manifests/`, nunca en
  `bulk_chunks/`.
- **Trazado de `Retrieve`.** Las llamadas internas se trazan en `PilotUsageLog`,
  no en `bedrock_queries`.

Contrato completo, con las reglas de implementación del filtro:
[SESSION_AND_RETRIEVAL.md](SESSION_AND_RETRIEVAL.md).

---

## 9. Ingesta de manuales

Un manual se convierte en chunks al subirlo, no al preguntar. La ruta vigente:
filtro de páginas (Haiku), Claude Batch con `BatchChunkingPrompt` (contrato
`INGESTION_CONTRACT_VERSION`), `BatchResultsParserService` escribe chunks y
sidecars en `bulk_chunks/`, y `BulkKbSyncService` sincroniza la Knowledge Base.
Los jobs viven en el worker (`SubmitClaudeBatchJob`, `PollClaudeBatchJob`,
`IngestBatchResultsJob`). La carga masiva por ZIP está desactivada en el piloto.
Detalle: [INGESTION_ROUTING.md](INGESTION_ROUTING.md) y
[WEB_CUSTOM_CHUNKING.md](WEB_CUSTOM_CHUNKING.md).

---

## 10. Banderas que definen la ruta

Las banderas del acompañante están **encendidas si la variable no existe**; el
texto `"false"` es el interruptor de apagado:
`FIELD_COMPANION_TURN_ENABLED`, `FIELD_COMPANION_EPISODE_ENABLED`,
`DOCUMENT_IDENTITY_SCOPE_ENABLED`, `RAG_EPISODE_SCOPE_ENABLED`. Producción no
las define, así que corren encendidas. `BEDROCK_RERANKER_ENABLED` (el rerank de
la ruta heredada) está apagada; el Rerank del acompañante es una llamada aparte
y no la lee. Catálogo completo:
[INVENTARIO_FLAGS_DE_COMPORTAMIENTO.md](INVENTARIO_FLAGS_DE_COMPORTAMIENTO.md).

---

## 11. Rutas heredadas que siguen en el código

| Ruta | Estado |
|---|---|
| `RetrieveAndGenerate` (`BedrockRagService#local_retrieve_and_generate`) | No atiende al acompañante desde el 5 de octubre de 2026. Reglas en `app/services/bedrock/AGENTS.md` |
| `Rag::CompanionPlan` (`companion_plan.txt`) | Ruta de plan estructurado, retirada por calidad y latencia; queda como salida si la decisión de `NextStep` no basta |
| `Rag::StructuredEvidenceRoute` | Detrás de `RAG_STRUCTURED_EVIDENCE_ROUTE_ENABLED`, apagada por defecto |
| `generation.txt` | Prompt de la ruta de generación anterior al acompañante |
| WhatsApp / Twilio | Dormido: webhook desmontado ([WHATSAPP.md](WHATSAPP.md)) |
| Carga masiva y panel de inquilino | Rutas comentadas en `config/routes.rb` |
| Módulo certificador | Detrás de `CERTIFIER_MODULE_ENABLED` |

---

## 12. Deuda arquitectónica conocida

Lo que hoy no cumple el diseño por módulos y conviene saber antes de tocarlo:

- **`BedrockRagService` (unas 5500 líneas)** concentra recuperación, armado de
  fuentes, generación, publicación y decisión del siguiente paso del
  acompañante, además de las rutas heredadas. Los módulos de la sección 4 son
  clases propias, pero el orden y el cableado viven aquí.
- **`ConversationSession` (unas 2500 líneas, un modelo)** orquesta la
  comprensión del turno: llama al intérprete, a la percepción, a `RoutePolicy`
  y a `CheckOutcome`. Es el mayor desvío de la regla de modelos delgados.
- **`RagQueryConcern`** reaplica guardas sobre el texto final (`after_guards`):
  la publicación tiene dos puntos de control.
- **`R1A_PROBE`** debía retirarse tras su smoke de producción y sigue emitiendo.
- **`companion_turn.txt`** no lo carga la aplicación; lo fija una prueba como
  prompt de referencia de las capturas VF5.

No hay un plan aprobado para resolver esta deuda. Cualquier extracción (por
ejemplo, sacar la orquestación del turno de `BedrockRagService` y de
`ConversationSession`) se mide con los replays acumulados y la suite completa,
según el método de `AGENTS.md`.

---

## 13. Documentos relacionados

| Necesitas | Lee |
|---|---|
| Reglas de ingeniería y método de trabajo por traza | [AGENTS.md](../AGENTS.md) y el `AGENTS.md` de cada carpeta |
| El diseño que dio la forma actual, sus contratos e historia | [field_companion/DISENO_FIELD_COMPANION_20261119.md](field_companion/DISENO_FIELD_COMPANION_20261119.md) |
| Corpus, pins y filtro de recuperación | [SESSION_AND_RETRIEVAL.md](SESSION_AND_RETRIEVAL.md) |
| Trazabilidad del piloto y exportación | [PILOT_TRACEABILITY.md](PILOT_TRACEABILITY.md) |
| Ingesta | [INGESTION_ROUTING.md](INGESTION_ROUTING.md) |
| Banderas | [INVENTARIO_FLAGS_DE_COMPORTAMIENTO.md](INVENTARIO_FLAGS_DE_COMPORTAMIENTO.md) |
| Despliegue y AWS | [PRODUCTION.md](PRODUCTION.md), [BEDROCK_SETUP.md](../BEDROCK_SETUP.md) |
| Costos | [SAAS_COST_MODEL_2026-06-12.md](SAAS_COST_MODEL_2026-06-12.md) |
| Etapa del producto | [PRODUCT_ROADMAP.md](PRODUCT_ROADMAP.md) |
| Aislamiento de inquilinos (objetivo, no entregado entero) | [MULTI_TENANT_ARCHITECTURE.md](MULTI_TENANT_ARCHITECTURE.md) |
| Mapa de toda la documentación | [README.md](README.md) |

Mantenimiento: un cambio que mueva un dueño de la sección 4, agregue una llamada
a un modelo, cambie la infraestructura o retire una ruta actualiza este archivo
en el mismo commit.
