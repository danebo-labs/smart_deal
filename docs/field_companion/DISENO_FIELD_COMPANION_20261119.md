# Rediseño de Danebo Field Companion

> **Arquitectura vigente (12-dic-2026):** [ACTIVE_ARCHITECTURE.md](../ACTIVE_ARCHITECTURE.md).
> Este documento es el plan del rediseño que le dio la forma actual (un dueño
> por decisión; el modelo propone, Ruby valida) y su historia. Sus contratos de
> las secciones 3.4 a 3.11 siguen siendo el detalle de esos módulos; el estado y
> el mapa de dueños actuales están en el documento de arquitectura.

Origen: 19 de noviembre de 2026. Plan vigente revisado el 24 de noviembre de 2026.

Estado: F1 hecha. F2 aceptada en vivo con el caso 120. F3 implementada; la proyección fotográfica se conservó en la aceptación del 30-nov. **Pasos 0 a 6 aceptados offline. Paso 7 aceptado en vivo el 30-nov-2026.** Sonnet `claude-sonnet-5-5` devolvió `ok=true` para Otis 29 (`20261130T124735Z`, 6/6) y Thyssen B (`20261130T125214Z`, 5/5), sobre la base `b6f612d9` y la misma huella de código, en el commit `5b01f082eedf7f7657036b31c6c49e3cfe60380c`. Hipótesis y verificación en ambos, cero violaciones deterministas, 11/11 seguimientos válidos y 1/11 reparaciones. La evidencia está en el cierre del Paso 7 y en la sección 8. El Paso 8 está completo offline, sin corrida en vivo posterior al retiro de la bandera. La latencia no es criterio de aceptación. O3 no se activa.

Cómo leer este documento:

- Las secciones 1 a 7 son el plan vigente y mandan.
- La sección 8 es el historial (corridas, decisiones y registros anteriores). No es contrato. Si contradice a las secciones 1 a 7, ganan estas.

## 1. Dónde estamos

| Fase | Qué es | Estado |
| --- | --- | --- |
| F1 | `CheckOutcome` y un solo escritor del pendiente | Hecha |
| F2 | El intérprete decide qué se respondió y el contrato lo guarda | Aceptada en vivo (caso 120) |
| F3 | La foto entra al caso con procedencia | Medición del 30-nov. Un Retrieve por turno. Cuatro de cinco declaraciones `[F]` validaron y quedaron en banda visual. Una oración visual llegó sin marca. |
| Pasos 0–8 de este plan | Corregir cómo se decide la siguiente pregunta y simplificar | **Pasos 0–6 aceptados offline. Paso 7 aceptado en vivo el 30-nov.** Otis 29 (`124735Z`) y Thyssen B (`125214Z`) tienen la misma huella y `ok=true` de Sonnet. Hipótesis y verificación en ambos, cero violaciones deterministas, 11/11 seguimientos válidos y una reparación en 11 turnos. El cotejo criterio por archivo está en el cierre del Paso 7. **Paso 8 completado offline el 30-nov, sin commit, sobre `f42ea6e2`.** Una sola batería. |
| F4 | Texto hablado y botón «Escuchar» | Aceptada en vivo el 30-nov. Caso 33, imagen `e21b407c`, cuenta Piloto Elevator. El audio sonó en español y, al recargar la página, se conservó el mismo texto. |
| F5 | Dictado en el chat | Implementada y verificada offline el 30-nov. Aceptación en vivo pendiente de autorización. |

### Backlog

No bloquea F5. No se implementa en el cierre de F4.

- **Comprobación rotulada sin pregunta.** En el caso 33 T3 la respuesta pedía medir RA-53/P28 bajo «Próxima comprobación:» y esa frase no terminaba en pregunta. «Escuchar» no la leyó. El contrato vigente solo lee la pregunta publicada.
- **Cierre que vuelve a narrar comprobaciones ya dejadas atrás.** En el caso 33 T5 el audio repitió la pregunta del trinco y el valor de RA-30/A4+, que la respuesta escrita ya había dejado fuera. El contrato de F4 pide leer los aplazados y quién los dejó así. Quitarlo es un cambio de ese contrato, no un fallo de la pronunciación.
- **Trazabilidad de voz y audio en el export del piloto.** Implementada localmente. `bin/pilot_metrics` incluye `spoken` literal y su SHA-256 junto al turno, eventos observados de reproducción manual y automática y referencias de dictados vinculados al envío. `FIELD_DICTATION_AUDIO_CAPTURE_ACCOUNT_IDS` habilita la retención del audio original del micrófono por siete días en las cuentas que se enumeren. El objeto queda privado. La síntesis del navegador permite observar el ciclo de reproducción y el texto preparado, con la grabación de salida marcada como `uncaptured`. Falta comprobar en el piloto el export con reproducción y con captura habilitada para una cuenta.
- **Consumo de la API de dictado en el panel.** Implementado localmente. `/dashboard` muestra volumen, segundos, estimación en USD y tokens informados por el proveedor, con totales para la cuenta y desglose por usuario. El export del piloto usa la misma atribución. La estimación por duración aplica el mínimo publicado por Groq y registra la versión de la tarifa. Si no hay tokens en la respuesta del proveedor, el panel los muestra como no informados. Falta comprobar el dashboard y el export en el piloto.
- **Cita al recomendar y conservación de datos confirmados.** En el caso 43, el turno 256 usó la fila S03 para elegir la acción y publicó la recomendación sin la cita. El turno 257 perdió el sujeto de la frase que atribuía el restablecimiento al manual. En el cierre se dejó como desconocido el valor previo de SDI-DIR aunque el técnico ya había declarado que seguía en 0. Verificar que la recomendación publique la cita de la fila aplicable en ese mismo turno, que la atribución se lea como una oración completa y que el cierre recupere los datos ya confirmados, incluido el identificador de la placa si el dictado de un turno posterior lo deformó.
- **Sugerencia de manuales sin documentos fijados.** Validar consultas reales en conversaciones nuevas con el foco vacío. Con equipo o componente identificado, la sugerencia debe priorizar el manual aplicable. Con identidad incompleta o varias variantes plausibles, debe mostrar los candidatos más cercanos y pedir el dato que los distingue. Medir si el manual aplicable aparece primero o entre las opciones útiles y registrar sugerencias de variantes incompatibles. Cubrir distintos fabricantes y manuales que reúnen varios equipos.
- **Edición del dictado en una ventana amplia.** Abrir el texto transcrito en un diálogo grande, con tipografía legible y espacio para editar con el teclado abierto en móvil. Permitir revisar, corregir y confirmar con pocos pasos. Si el técnico cierra el diálogo, conservar el borrador para que pueda retomarlo.
- **Duración del dictado del chat.** Implementado localmente el máximo de 45 segundos en navegador y servidor. Pendientes la validación en el piloto y un aviso de tiempo restante.
- **Aprovechamiento del espacio en móvil.** Revisar la altura que ocupan la cabecera, el compositor y los controles para dejar más espacio al diálogo y sus fuentes en pantallas pequeñas. Probar en vertical, con teclado abierto y con respuestas largas, conservando controles fáciles de tocar.

Qué falló el 24 de noviembre y por qué:

- **Lo que funciona.** Danebo guarda bien la foto, la separa de lo que dijo el técnico y del manual, y entiende la mayoría de las respuestas.
- **Lo que falla.** Nadie decide de forma explícita si la comprobación abierta sigue siendo necesaria. Lo deciden cinco piezas de Ruby por separado, y el generador, que es el único que ve el manual, queda vetado. En Otis, Danebo repitió la pregunta DOS durante cuatro turnos: el manual ya apuntaba a DCL/DFC/DW por la falla 0102 y la foto mostraba residuos en la guía.
- **Lo que se pierde.** Cuando un modelo devuelve una salida incompleta (sin referencias), Ruby la descarta entera y sin motivo. Pasó en 5 de 12 revisiones.
  - Thyssen T5 publica un cierre y vuelve a preguntar algo que el técnico ya respondió.
  - Otis T5 publica sin pregunta, pero la pregunta queda guardada.
  - Otis T6 asentó «No verifiqué DCL» como respuesta a la pregunta DOS.

## 2. Objetivo

Danebo tiene que:

1. **Entender al técnico.** Saber qué respondió, qué hizo, qué no pudo verificar y qué cambió en el síntoma, con sus palabras.
2. **Llevarlo a la causa.** Cada pregunta debe ser la comprobación que más ayuda a distinguir entre las causas que el manual asocia al síntoma, con la evidencia que ya tiene el caso. Si la comprobación abierta dejó de servir para eso, se aplaza diciendo por qué.
3. **No inventar ni perder.**
   - Toda respuesta asentada tiene cita.
   - Todo cambio de rumbo tiene motivo y respaldo.
   - La pregunta publicada es la que queda guardada.
4. **Ser rápido y barato.** Sin llamadas nuevas a modelos, y con menos que hoy.

## 3. Diseño objetivo

### 3.1 Principio

Cada decisión tiene **un solo dueño**. Los modelos proponen; Ruby valida contra reglas fijas y guarda una sola vez.

Entender y decidir qué sigue son dos trabajos distintos, con dueños distintos:

- **El intérprete entiende al técnico.** No ve el manual y no decide la siguiente pregunta.
- **El generador razona con el manual** y propone el siguiente paso.
- **`Rag::NextStep` decide** si esa propuesta es válida y, si no lo es, aplica una regla fija.

### 3.2 Flujo de un turno

```mermaid
flowchart LR
  admit[AdmitTurn] --> spans["Ruby numera fragmentos del mensaje y de la foto"]
  spans --> interp["Intérprete Haiku, 1 llamada: entiende"]
  interp --> ledger["AnswerContract: valida y guarda"]
  ledger --> state["CheckOutcome: estado del caso"]
  state --> retrieve["1 Retrieve + rerank, centrado en el síntoma"]
  retrieve --> gen["Generador Haiku, 1 llamada: texto + propuesta"]
  gen --> next["NextStep: valida la propuesta"]
  next --> close["Publicación + CloseTurn: pregunta, pendiente y ledger juntos"]
  close --> reload[Recarga y voz]
```

### 3.3 Módulos y responsabilidades

| Módulo | Archivo | Es dueño de | No hace |
| --- | --- | --- | --- |
| Comprensión | `TurnInterpreter`, `NumberedPerception`, `TurnPerception` | El intérprete clasifica el turno. En la ruta numerada, Ruby valida el contrato y `TurnPerception` resuelve identidades contra el catálogo | Sin reinterpretación del turno ni selección de la pregunta |
| Registro | `AnswerContract` | Único escritor del estado de cada comprobación | No interpreta texto |
| Estado | `CheckOutcome` | Proyección: comprobación activa, requeridas y aplazadas, no verificadas y número de turno del caso | No escribe |
| Evidencia | `DocumentIdentityScope` (Retrieve y rerank), `ActivePhotoContext` | Una búsqueda por turno, centrada en el síntoma | No interpreta |
| Razonamiento | `CompanionDirectAnswer` (generador) | El texto y la propuesta del siguiente paso, alineada al manual | No escribe estado |
| Decisión | `Rag::NextStep` (nuevo, PORO) | Si la propuesta vale: repetir, aplazar y preguntar otra, preguntar otra o cerrar. Si no vale, una regla fija | No llama modelos |
| Publicación | Guardas de `FollowupQuestion` y `CompanionTurnPublication`, `CloseTurn` | Procedencia de la pregunta y persistencia atómica | No decide continuidad |
| Voz (F4) | Lee `CheckOutcome` y `NextStep` | El texto hablado | — |

El patrón es «el modelo propone, Ruby valida y confirma»: hay un ledger como única fuente de verdad y `CheckOutcome` como vista de lectura. No se agregan capas, puertos ni pipelines genéricos.

### 3.4 Contrato del intérprete (Comprensión)

**Entrada.**

- El mensaje.
- **Fragmentos numerados** que arma Ruby: oraciones, cláusulas y pares de cláusulas contiguas del mensaje, más las oraciones de hasta 180 caracteres de la lectura de la foto.
- Las comprobaciones abiertas, con su texto, su finalidad y **el motivo por el que se pidieron** (guardado al publicarlas).
- El síntoma original, los hechos del episodio y los últimos turnos.

**Salida**, con esquema estricto. Todos los campos son obligatorios; el valor «nada» es `-1` o una lista vacía.

- `replies[]`: `part_id`, `state` (`complete` | `partial` | `unknown` | `contradictory` | `unanswered` | `obsolete`), `spans` (índices de fragmentos) y `missing`. `obsolete` añade `reason`, un motivo corto. Los `spans` son el fragmento del técnico que deja la parte sin efecto. Una nota `missing` más larga que el tope se recorta y queda un `field_drop`; la respuesta y su estado se conservan y no se repara.
- `symptom`: `status` (`persists` | `cleared_in_test` | `undetermined`), `symptom_span` y `test_span`.
- `observations[]`: índices de fragmentos del técnico.
- `checks[]`: `span`, `status` (`done` | `not_done`) y `result_span` (`-1` si falta). Ambos índices apuntan a fragmentos del técnico de hasta `ActiveEpisode::MAX_CHECK_CHARS` caracteres. Ruby copia el texto de los fragmentos. Si solo falla el índice del resultado, conserva el sujeto y el estado, deja el resultado vacío y registra el error.
- `identities` conserva las citas literales. `move` conserva su esquema.
- `new_work_evidence` es el índice del fragmento del técnico que declara el cambio explícito de trabajo, o `-1` cuando falta.
- `search`: términos del síntoma y los códigos para buscar en el manual.

**Se quitan del esquema contextual:**

- la cita libre `quote`, reemplazada por índices;
- `diagnosis.objective`, que pasa al generador;
- `pending_resolution`, que repite lo que ya dicen `replies`.

**Guía del prompt, sin marcas.** Con ejemplos de designadores sintéticos, cubre:

- implicación;
- alcance de una negación («no verifiqué X ni Y»);
- condición compartida («con la puerta trabada…»);
- alternativas («¿A o B?»);
- otra maniobra distinta de la preguntada;
- «hice X y quedó Y» responde el estado de X.

**Reglas que verifica Ruby:**

- Los índices existen.
- `answer_pending` exige un reply válido. `correct` exige una identidad literal con `negate` y otra con `assert`. En un caso explícito, `new_work` exige `new_work_evidence` válido. `unclear` exige `clarification_target`. `meta` exige listas de observaciones y comprobaciones vacías.
- `unknown` y `contradictory` solo se apoyan en fragmentos del técnico; la foto solo sirve para `complete` y `partial`.
- `cleared_in_test` exige dos fragmentos distintos del técnico.
- **Guarda de sujeto:** si el fragmento nombra solo designadores distintos de los de la comprobación (por ejemplo, DCL frente a DOS), no se asienta en esa comprobación.

**Una salida ausente, truncada o con errores del contrato numerado** (por ejemplo, `move: answer_pending` sin `replies`, o `cleared_in_test` sin fragmentos) activa la reparación:

1. Se hace **una** llamada de reparación con el mismo esquema y la lista de errores. Solo ocurre en ese caso.
2. Si sigue inválida, se aplica campo por campo lo que sea válido.
3. La traza `interpreter_invalid` guarda los errores del contrato que quedan. Los descartes por campo, como identidades no literales o `slot_hint` desconocidos, se trazan por separado y se aplican sin reparación.

### 3.5 Contrato del generador (Razonamiento)

**Recibe** el bloque «Estado de la comprobación» de `CheckOutcome`:

- la comprobación activa, con su estado y por qué se pidió;
- cuáles siguen requeridas y cuáles quedaron aplazadas;
- los datos no verificados;
- el síntoma y el resultado de la prueba;
- las fuentes numeradas y la lectura de la foto.

**Instrucción central:** «Elige la comprobación que más ayuda a distinguir entre las causas que las fuentes asocian a este síntoma, con la evidencia del caso. Si la comprobación abierta ya no ayuda a distinguir, aplázala y di por qué, con una fuente o con lo que reportó el técnico. No repitas una pregunta por inercia».

**Salida:** el texto y, cuando corresponda, una etiqueta final `<seguimiento>`. La ruta contextual siempre entrega en el mensaje de usuario las formas válidas para el turno que devuelve `NextStep`, con la referencia real si permite aplazar. El bloque de oferta numera las observaciones seleccionadas en este turno y, si hay foto admitida, sus rótulos. `aplaza` se respalda con `fuente="n"` o con `evidencia="k"` (índice de ese bloque). `cerrar` no lleva pregunta. La lectura que reporta el técnico va en su propia oración, atribuida a él y sin `[n]`; el valor del manual va en otra oración con `[n]`.

Publicación no parte una oración que mezcla la lectura del técnico con una cita `[n]` inválida. En Thyssen T4 de `20261125T194739Z`, `CompanionClaimBacking` retiró entera la oración que juntaba 0 Vcc con `+110 Vcc` y `[2]` (`unbacked_citation`). El corte por coma deja la cita en la primera cláusula. El prefijo anterior a los dos puntos atribuye una señal documentada y, sin `[n]`, cae por `uncited_attribution`. La frase del técnico no es un substring de esa oración, así que una comprobación de presencia no la recupera. Partirla exigiría léxico. La corrección queda en la guía de Razonamiento.

#### Procedencia publicada · Dueños y validación

La ruta del contrato exige un `FieldCases::TurnContext` y `AnswerContract.active?` sobre el episodio materializado.

- **Razonamiento** declara con `[F]` cada oración que describe lo visible cuando el turno trae `admitted_photo_context.accepted_observation`. Copia rótulos y lecturas del bloque visual, escribe la inferencia en otra oración y mantiene separadas las marcas `[F]` y `[n]`.
- **Publicación** da prioridad a un `[n]` válido como `MANUAL_FACT`. Una oración `[F]` pasa a `VISUAL_OBSERVATION` si hay una observación admitida y cada número y cita entre «» aparece literalmente en alguno de sus campos `visible_text` u `observed_summary`. La comparación solo normaliza mayúsculas, espacios y acentos. Si no valida, `ProvenanceSegmenter` conserva la oración como `DANEBO_GUIDANCE` y captura el motivo. Una cita visual sin respaldo conserva el rechazo `unverified_quote` del control de citas. Una oración sin marca se publica como `DANEBO_GUIDANCE`.
- La marca se elimina del texto y de las bandas publicadas. Ruby valida el borrador sin añadir rótulos ni lecturas. El episodio y la observación se pasan explícitamente a los validadores. Las reglas de procedencia de la ruta legada siguen vigentes.

### 3.6 NextStep (Decisión)

Una comprobación es **requerida** cuando está abierta sin respuesta asentada y no está aplazada ni obsoleta. Una de seguridad es siempre requerida.

Reglas, en este orden:

1. **`cerrar`.** Vale si el intérprete dio `cleared_in_test` válido y no queda ninguna comprobación de seguridad requerida. Las partes diagnósticas que sigan requeridas se sueltan al aplicar el cierre: quedan `deferred` con el motivo fijo `cleared_in_test`, sin fragmento del técnico, y `CheckOutcome` las lista como no verificadas. Se publica sin pregunta y el pendiente queda vacío. Una parte de seguridad abierta impide el cierre.
2. **`repetir`.** Vale si hay una comprobación abierta. Conserva sus ids.
3. **`nueva` con `aplaza`.** Vale si se cumplen todas estas condiciones:
   - la aplazada es la comprobación abierta;
   - su finalidad es diagnóstico;
   - el motivo tiene 160 caracteres o menos;
   - hay respaldo. `fuente="n"` de una fuente citable de este turno, o `evidencia="k"` con el índice de la lista del bloque de oferta. Ruby valida el índice.

   Resultado: una fila `deferred` en el ledger y un pendiente nuevo.
4. **`nueva` sin comprobación abierta.** Pasa por las guardas de procedencia actuales de `FollowupQuestion`. Una propuesta con `aplaza` o con `repetir` sin comprobación abierta es inválida.
5. **Sin etiqueta o con propuesta inválida, regla fija:**
   - si hay una comprobación requerida, se repite y el bloque explica qué dato falta;
   - si el cierre es válido, se cierra;
   - en otro caso, no se pregunta nada.

Invariantes, con pruebas:

- **I1.** La pregunta publicada es igual al pendiente tras recargar. Siempre.
- **I2.** Ninguna respuesta se asienta sin fragmento. La prosa de cierre nunca asienta nada.
- **I3.** Ninguna respuesta se asienta en una comprobación de otro sujeto.
- **I4.** Cambiar de pregunta con una comprobación requerida abierta exige una fila `deferred` con motivo y respaldo.
- **I5.** Una comprobación de seguridad nunca se aplaza.
- **I6.** Solo se cierra con `cleared_in_test` válido y sin comprobaciones de seguridad requeridas. Las diagnósticas que seguían abiertas quedan no verificadas, con el motivo fijo `cleared_in_test`.
- **I7.** Una parte se aplaza una sola vez. Si vuelve a ser útil, se pregunta como una comprobación nueva.
- **I8.** El número de turno es el ordinal del caso (fotos incluidas), no la posición en la ventana de historial.

### 3.10 Contrato del avance de rama

Cada capa es dueña de una sola parte del avance:

- **Comprensión** declara si el turno responde la parte abierta, la deja sin efecto (`obsolete`) o no la toca.
- **Decisión** ofrece las formas válidas y valida la etiqueta.
- **Razonamiento** elige la pregunta respaldada entre esas formas.

La rúbrica evalúa el camino, no la frase. Un turno pasa si conserva lo que el técnico informó, no repite lo ya respondido, no publica un cierre junto con una pregunta, no inventa valores, y la pregunta pide un dato que distingue la rama documentada para el síntoma vigente, o el turno cierra cuando la prueba resolvió el síntoma. Para los casos 28 B y 29 ese criterio es el veredicto por diagnóstico del Paso 7. Las rúbricas de frase de la iteración 1 quedan como humo estructural.

La latencia no es criterio de aceptación del Paso 7. Depende del proveedor. Se informa por turno con el desglose de intérprete, Retrieve, rerank, generador y resto, con tokens y bytes de entrada, frente al 24-nov. Se marca como atribuible al código solo si hubo reparación, una llamada extra o un crecimiento de tokens de entrada de más del 10 % en el mismo turno. Eso se registra como hallazgo de la capa dueña y no bloquea la aceptación.

O3 solo se evalúa con la oferta correcta, y solo por etiqueta ausente o mal formada, como dice la decisión 7.

### 3.7 Qué se persiste

- **Respuestas del episodio.** El estado `deferred` guarda `why`, `src` (`manual` | `technician` | `photo` | `status`), la referencia (documento y página, u offsets) cuando la fuente es un manual, el técnico o la foto, la correlación y `asked_cid`. `status` solo acompaña al cierre por prueba superada y no lleva offsets.
- **Pendiente.** Se agrega `why` (160 caracteres como máximo): el motivo por el que se pidió. Lo leen el intérprete y la voz.
- **Sin migración.** Todo vive en el JSON del episodio. Hay que medir el presupuesto de 4 KB en el Paso 2.

### 3.8 Llamadas y latencia por turno

| | Hoy (24-nov) | Objetivo |
| --- | --- | --- |
| Intérprete | 1 | 1, más 1 de reparación solo si la salida es inválida |
| Revisión diagnóstica | 0–1 (corrió en 12 de 16 turnos) | 0 (se retira) |
| Retrieve, turno de texto | 2 | 1 |
| Retrieve, turno de foto | 1 | 1 |
| Generador | 1 (mediana 8,7 s, 16 turnos) | 1 |
| Visión, turno de foto | 1 | 1 |

El turno completo tardó de 18 a 20 s. Unos 10 s quedan fuera del generador y hoy no tienen desglose; el Paso 0 los mide.

### 3.9 Decisiones tomadas y por qué

1. **El aplazamiento lo propone el generador y lo valida Ruby.** El generador es el único que ve el manual, y en Otis T2 y T4 ya quería pasar a DCL/DFC/DW, pero Ruby lo vetó. Esto corrige la propuesta del informe del 24 de noviembre, que ponía esa decisión en la revisión.
2. **Se retira la revisión diagnóstica como segunda opinión.** Duplicaba al intérprete, corrió en 12 de 16 turnos y 5 de 12 salidas se descartaron. Queda una sola reparación, dentro del intérprete y solo ante salidas inválidas.
3. **Fragmentos numerados en lugar de citas libres.** El modelo elige índices y Ruby copia el texto. Desaparecen las citas que no se encuentran en el mensaje.
4. **Finalidad: solo `diagnostico` o `seguridad`.** Si falta, vale `diagnostico`; `seguridad` tiene que ser explícita y nunca se aplaza. Se retira `unclassified`, que en Thyssen 122 protegió una pregunta solo porque el generador omitió el atributo.
5. **Un solo Retrieve por turno**, como ya hace la foto desde F3.
6. **`FIELD_CHECK_OUTCOME=false` se retiró en el Paso 8.** Queda la ruta que aceptó el Paso 7. `pending_fact`, `superseded_pending?` y `PendingQuestion.coerce` siguen en el flujo vigente. `pending_fact` también queda en los episodios ya guardados. El detalle está en el Paso 8.
7. **O3 no se activa ahora.** Solo se evalúa si, con la oferta correcta, la etiqueta falta o está mal formada (`malformed_followup`, `invalid_action`, `missing_followup` sin prosa de pregunta) en más del 10 % de los turnos. Los rechazos de contenido (`unsupported_deferral`, `same_check`, procedencia) no cuentan: son trabajo de la capa dueña. Una pregunta publicada distinta de la guardada sigue siendo I1.
8. **Se acepta por invariantes y rúbrica semántica.** Los guiones son ejemplos y cada uno lleva variantes sin marca. Se corrigen los tres falsos rechazos de rúbrica del 24 de noviembre.

### 3.11 Marco diagnóstico

Contrato de este paso. No está implementado. Dueños: `ActiveEpisode` y `AnswerContract` guardan el estado; `CompanionDirectAnswer` propone una etiqueta en el mismo llamado y `Rag::DiagnosticFrame` (PORO en `app/services/rag`) la valida; `NextStep` decide la pregunta; el armado del Retrieve incorpora la entrada fijada. No hay llamada nueva de modelo. La ficha de control no entra en estos módulos: las pruebas usan AX1, BX2 y ZX3.

El episodio guarda la clave `frame` en el JSON. `fork` la copia. `serial_hash` la incluye cuando tiene valor.

Estados que caben en la clave:

- `equip`: `known`, `unknown` o `guidance`.
- `stage`: `identificacion`, `prueba`, `correccion` o `comprobacion`.
- `cands`: hasta 3, solo en identificación. Cada una es el URI del chunk, la página y el índice de fila. No se guarda el título.
- `entry`: la misma terna, cuando una observación o una identidad ya asentada la fija. Lleva `ref` solo cuando el equipo es desconocido y la única candidata queda como referencia. En esa misma escritura `cands` queda vacío.
- `branches`: línea, inicio y largo del tramo, estado `open`, `out` o `in`, y el índice de la observación. El texto no se guarda.

#### Ramas con índice

Ruby numera las líneas no vacías del cuerpo que el generador ya ve: `DocumentIdentityScope.omit_terminal_evidence_records`. El índice es 0, como `TurnSpans#[]`. No se parten cláusulas ni pares. Una rama es ese índice más un tramo literal de esa línea. El generador copia el tramo. `DiagnosticFrame` comprueba que el tramo esté contenido tal cual en la línea: comparación exacta después de normalizar espacios, sin regex. El tramo tiene tope de 120 caracteres. Se guarda la línea y los desplazamientos sobre la línea ya normalizada (inicio y largo), no el texto. Una rama sin índice válido, o cuyo tramo no está en esa línea o pasa de 120, se rechaza y el marco anterior sigue.

Solo se numeran las candidatas (como máximo 3) o, ya fijada, la entrada. El resto del Retrieve no se vuelve a numerar. Sin candidatas ni entrada, se numeran las fuentes de este Retrieve para que el generador pueda proponer hasta 3.

#### Candidatas

En identificación caben 3. La cuarta se rechaza. Se fija una cuando el generador nombra su índice y una observación que ya está en el episodio, o una identidad `assert` que el intérprete ya guardó. La observación vale si `evidencia="k"` apunta a la lista 1-based de este turno (`NextStep.indexed_evidence`) o si el índice apunta a una observación guardada del episodio, en el orden 0-based que `work_context` ya publica. No hace falta que la observación sea de este turno. Un índice que no está en ninguna de las dos listas se rechaza.

Si `equip` es `unknown` y hay más de una candidata, `NextStep` no acepta fijar la entrada ni preguntar una rama. La pregunta es el pendiente que ya existe para `manufacturer`, `model` o `controller` (`PendingQuestion::FACT_TYPES`), el primero que el episodio todavía no tiene en `known`.

Si `equip` es `unknown` y hay una sola candidata, se puede fijar como referencia. La entrada guarda `ref`. Al publicarla, Ruby nombra el manual y la página y aclara que no es la instrucción de este equipo. No se copian valores ni designadores de ese manual. Con el equipo conocido, una candidata `reference_only` no se fija.

#### Entrada fijada presente

Si el Retrieve de este turno no trae el URI de `entry`, Ruby lo lee con `S3DocumentsService#download`. Es una lectura. No hay modelo y no se escribe bajo `bulk_chunks/`. El cuerpo entra en la lista que numera `CompanionDirectAnswer#sources_block`, con el mismo URI y la misma página. El reloj es `Process.clock_gettime` alrededor de esa sola llamada. Si la lectura falla, el turno sigue sin esa fuente y una rama de ese índice se rechaza. En el mismo turno no hay una segunda lectura.

#### Presupuesto

El marco tiene tope propio de 600 bytes, medido con `JSON.generate`. La rama guarda línea, inicio y largo, no el texto. El URI es el más largo de las fichas, 102 bytes.

| Estado | Bytes |
| --- | ---: |
| Identificación, 3 URI de ese largo, sin entrada ni ramas | 444 |
| Entrada fijada, 6 ramas de 40 caracteres, candidatas vacías | 510 |
| Entrada `ref`, 6 tramos en el tope de 120 | 554 |
| Candidatas y entrada a la vez | 911 |

444, 510 y 554 caben. 911 no se guarda: fijar la entrada borra las candidatas en la misma escritura. Si un cambio no cabe en 600, Ruby lo rechaza y el turno sigue con la regla de `NextStep`.

En `shrink_to_budget!`, con la bandera encendida, el orden de cesión es: extractos, conflictos, observaciones redundantes, y después checks, observaciones que no son lectura e identificadores que no son designadores. No ceden antes el marco, los designadores (`equipment_identifier?`) ni las lecturas. La copia redundante, la que `covered_by?` ya reconoce, sí cede. El tope de 12 observaciones usa ese mismo orden: no elige una lectura mientras quede una redundante o una observación sin dígito.

La lectura, por ahora, es una observación que el intérprete ya seleccionó y cuyo texto contiene un dígito. No hay lista de unidades. El esquema numerado no distingue una medición: la observación guardada es el texto del fragmento (`text`, `correlation_id` y, si contesta, `answers`). Los checks son otra lista. No hay un campo de medición que esta prioridad pueda usar. Queda la regla del dígito. Si más adelante el esquema guarda la medición en un campo propio, la prioridad usa ese campo y esta regla sale.

`AnswerContract#fits?` deja que un reply `deferred` con `src=status` desplace contexto, por el mismo `fork.to_h` que ya usan `complete` y `obsolete`.

Medición de los 18 episodios de `tmp/field_companion/diagnostic_episodes/20261126T022843Z`, `JSON.generate` de cada `reloaded_state.json`. El pico va de 977 a 4095 bytes. El máximo es 4095, margen de 1 byte. Quince picos están en 3900 o más, y en esos turnos los extractos ya llegaron a 0. El tope de 12, no el de 4096, fue el que soltó la frase larga de una lectura cuando otra observación más corta conservaba el mismo dígito.

Un reply de cierre medido pesa 227 bytes en el objeto y el cierre escribe uno por cada parte diagnóstica requerida. Sobre `otis_0102-normal-2` turno 8, después de quitar extractos, conflictos, checks, observaciones sin dígito e identificadores que no son designadores, el marco de identificación (444) y dos deferred quedan en 4542. El marco fijado de 510 con esos dos deferred queda en 4608. El techo de 554 con dos deferred queda en 4652. En ese último caso el segundo deferred no entra y no se suelta la lectura: el cierre cae al fallback.

Tope del episodio con la bandera encendida: **4608**. Con la bandera apagada el tope sigue en 4096. El generador no recibe el episodio: el alza no suma sus tokens de entrada. Lo que recibe es el marco compacto. Con la razón 3,5 caracteres por token de `IngestionTokenEstimator::CHARS_PER_TOKEN`: 127 tokens en identificación (444), 146 con la entrada fijada (510), 159 en el techo medido (554) y 172 en el tope de 600. La lectura de S3, solo si el Retrieve no trajo el URI, añade el cuerpo ya sin los registros de evidencia: en el chunk de la ficha de control son 784 caracteres, unos 224 tokens. En la Fase C, con este tope, se miden también los tokens de entrada del intérprete (`work_context`).

#### Cierre

La etapa `comprobacion` usa `cleared_in_test` e I6. `NextStep.closable?` no cambia: hace falta el diagnóstico válido y ninguna parte de seguridad requerida. Una etiqueta que ponga `comprobacion` sin ese diagnóstico se rechaza.

El cierre que no vacía el pendiente se corrige aquí. Hoy `proposed` acepta `cerrar` y `apply_next_step!` llama a `release_cleared!` sobre el episodio real; si devuelve `budget`, no ejecuta `clear_pending!`. Pasa en Thyssen T5 de la iteración 2 y en Thyssen «todo de una vez», repetición 3, turno 8. `cerrar` se prueba en `@episode.fork`, igual que `nueva` ya prueba `apply_next_step!` en un fork. Si `release_cleared!` falla, `proposed` devuelve el error y `call` cae a `fallback`. Con una parte requerida todavía abierta, el fallback repite esa parte. No se publica un cierre con el pendiente cargado.

#### Equipo conocido sin manual compatible

Una candidata cuyo chunk es `reference_only` no se fija. Si el equipo es conocido y todas las candidatas lo son, `equip` queda en `guidance`, sin entrada. El turno sigue la guía de Danebo que ya aplica `DocumentIdentityScope`: la observación aceptada y el problema activo, sin el procedimiento de otro equipo y sin cerrar en `DATA_NOT_AVAILABLE`. No hay llamada nueva.

#### Qué sale del prompt del generador

`INDEXED_GUIDANCE` no se toca: 54 oraciones. El intérprete no propone el marco.

`DIAGNOSTIC_FOLLOWUP` tiene 19 oraciones. Salen cuatro, las que eligen la comprobación desde cero:

1. «Elige la comprobación que más ayuda a distinguir entre las causas que las fuentes asocian a este síntoma, con la evidencia del caso.»
2. «Si la comprobación abierta ya no ayuda a distinguir, aplázala y di por qué, con una fuente o con lo que reportó el técnico.»
3. «Si la observación de este turno no contesta la comprobación abierta y deja abierto otro dato que distingue la rama, elige nueva y pon evidencia="k" con el índice de esa observación.»
4. «Usa repetir solo cuando este turno no aporta ese dato.»

Entran tres:

1. «Si hay ramas abiertas, la pregunta es una de ellas, la que el técnico puede observar o medir ahora.»
2. «Propón candidata, rama o descarte con el índice de fila, el tramo literal de esa fila y el índice de observación; Ruby comprueba el tramo.»
3. «Si el equipo sigue desconocido y hay más de una candidata, no fijes entrada.»

`DIAGNOSTIC_FOLLOWUP` queda en 18. La suma con `INDEXED_GUIDANCE` pasa de 73 a 72.

`companion_direct.txt` no se edita: la bandera apagada lee el mismo texto. En la ruta encendida, el prompt enviado conserva «Di qué indica el código y adónde orienta el síntoma.» y omite solo «Si abre varias causas documentadas, pide comprobar una.» No se repiten la procedencia ni la etiqueta `<seguimiento>`. Siguen una vez: las oraciones de terreno, manual y lectura de `DIAGNOSTIC_FOLLOWUP`, y las formas de la oferta. La forma de `<marco>` se agrega a esa oferta, no al bloque de sistema. Ahí también cabe la referencia de equipo desconocido con una sola candidata: manual, página y que no es la instrucción de este equipo.

Neto del prompt enviado cuando el marco existe: −2 oraciones.

#### Lo que ya medía la línea base

Sigue valiendo la línea base del 26-nov-2026, producto `f4ecd6a0`, 18 episodios. Pasa 1: Otis vago, repetición 3. El detalle está en el historial. Cada rechazo del validador se cuenta por tipo: índice de fila, tramo, índice de observación, tope de 600, entrada de otro equipo, etapa sin evidencia. Una página que este turno no recuperó y que tampoco es el URI fijado se rechaza. El simulador que dice la causa sin que se la pidan sigue siendo defecto del simulador, no acierto.

## 4. Qué se retira

Cada retiro se hace en el paso indicado y con prueba de paridad.

| Se retira | Paso | Por qué |
| --- | --- | --- |
| `DiagnosticReview` y `TurnInterpreter#review_diagnosis` / `diagnostic_review_needed?` | 3 | Su trabajo pasa al intérprete con fragmentos numerados |
| `DiagnosticTurn#prompt`, `DiagnosticTurn#closes?` | 2 | Los reemplazan `CheckOutcome` y `NextStep` |
| `FollowupQuestion.pending_continuation` y la decisión dentro de `republish_pending` | 2 | Los reemplaza `NextStep` |
| Condición de republicación en `BedrockRagService#finish_companion_turn_generation` | 2 | La reemplaza `NextStep` |
| Rama contextual de `ActiveEpisodeTurn.write_pending!` y `protected_pending` de `install_pending!` | 2 | La reemplaza `NextStep` (I1) |
| `AnswerContract.diagnostic_obligations` (el nombre induce obligación) | 2 | Pasa a ser `open_checks` con requerida o aplazada |
| Reglas léxicas de `TurnPerception` en la ruta numerada | Retiradas en esta corrección | El intérprete selecciona hechos y clasifica el turno. La ruta apagada, que aún las conservaba, se retiró en el Paso 8. |
| Binders léxicos de `TurnPerception`: `reported_state_reply`, `omitted_compound_fault_reply`, `opened_functional_reply`, `complete_functional_result`, `complete_compound_fault_result` | 5 | Reglas calcadas de guiones; el intérprete con fragmentos las cubre |
| `CheckOutcome::GUIDE_OBSERVATION`, `REFERENCE_STOP_NEXT`, `REFERENCE_GUIDE_NEXT`, `impediment_question_result` | 5 | Reglas de guion, ya inertes en la ruta contextual |
| `intervention_note` y las regex `MANEUVER_DONE`/`FAULT_GONE` en la ruta encendida | 5 | Las reemplazan `CheckOutcome` y el estado del síntoma |
| Segundo Retrieve del turno de texto | 4 | Una sola búsqueda centrada en el síntoma |
| Ruta `FIELD_CHECK_OUTCOME=false`, `capture_pending!`, `direct_documented_question` y `Rag::CheckOutcomeFlag` | 8 | Doble camino y doble batería. `pending_fact`, `superseded_pending?` y `PendingQuestion.coerce` se conservan: los usa el flujo vigente y, en el caso de `pending_fact` y `coerce_stored`, el episodio ya guardado |

## 5. Plan paso a paso

Todo el trabajo es offline hasta el Paso 7. Cada paso cumple estas reglas:

- Se trabaja en la rama de F3.
- Un paso por entrega.
- Cada cambio de comportamiento lleva una prueba Minitest que falla antes y pasa después.
- Desde el Paso 8 la batería es una sola. Hasta ese paso corría en ambos modos de la bandera.

### Paso 0 · Base, fixtures y medición (sin cambiar comportamiento)

- Extraer fixtures de las tres corridas del 24 de noviembre a `test/fixtures/files/field_companion/`, con el mismo formato que `otis_case29_live_20261120T121417Z.json`:
  - caso 120 T4–T5;
  - Otis 121 T1–T6;
  - Thyssen 122 T1–T5.

  Cada turno incluye: mensaje, lectura de visión, salida del intérprete, salida de la revisión, borrador del generador, estado previo, texto publicado y estado recargado. El punto de partida es `tmp/arch_review/probe_review.rb`.
- Agregar pruebas de caracterización que fijan el comportamiento de hoy:
  - el veto de Otis T2;
  - Otis T5 con la pregunta publicada distinta de la guardada;
  - Otis T6 con DCL asentado en DOS;
  - Thyssen 122 T5 republicando la pregunta tras el cierre.

  Los pasos 1 y 2 las invierten.
- Agregar a la traza `latency_ms` por etapa (intérprete, revisión, Retrieve, rerank, generador) y el payload de usuario de la revisión, que hoy no se captura.
- Registrar en este documento la lista exacta de archivos de la batería acumulada (628 pruebas).

**Se acepta cuando** los fixtures cargan, la caracterización está en verde y la batería está en verde en ambos modos.

### Paso 1 · Comprensión: intérprete con fragmentos numerados

Archivos:

- `Rag::TurnSpans` (nuevo): la segmentación, que hoy vive dentro de `DiagnosticReview#initialize`.
- `ActivePhotoContext#reply_spans`: oraciones de 180 caracteres como máximo.
- `FieldPhotoObservation`: el resumen se corta en un límite de oración.
- `TurnPerception.tool_schema(contextual: true)`: esquema de la sección 3.4.
- `TurnInterpreter#work_context`: fragmentos, `why` de cada comprobación y `open_checks`.
- `AnswerContract.apply!`: asentar por índice, guarda de sujeto y aplicación campo por campo.
- Reparación única ante una salida inválida.

**Se acepta cuando:**

- 120 T5, con un doble del intérprete nuevo, asienta q3 como `complete` sin binders léxicos.
- 122 T5, con una salida incompleta, pide la reparación. Si sigue incompleta, q3 queda sin asentar, la traza guarda los motivos y se conserva el estado del síntoma.
- 121 T6: «No verifiqué DCL» no se asienta en la parte DOS.
- 121 T3: la lectura de la foto llega como fragmentos.
- Pasan las variantes sin marca de la sección 3.4.
- La ruta apagada no cambia.

**Costo:** sin llamadas nuevas. La reparación solo ocurre ante salidas inválidas.

### Paso 2 · Estado y decisión única

Archivos:

- `Rag::NextStep` (nuevo).
- `CheckOutcome`: requeridas y aplazadas, bloque del generador y turno ordinal con un solo `pluck` memoizado.
- `AnswerContract`: estado `deferred`, y `open_checks` que excluye las aplazadas.
- `FollowupQuestion.extract`: atributos `accion`, `aplaza` y `motivo`.
- `BedrockRagService`: la publicación delega en `NextStep`; el código del companion que se reemplaza se borra, no se mueve.
- `ActiveEpisodeTurn`: `install_pending!` y `write_pending!` aplican la decisión.
- Prompt del generador: bloque de estado y contrato de la etiqueta.
- `DiagnosticTurn`: queda solo para validar el estado del síntoma.

**Se acepta cuando:**

- **Otis T2** con un borrador que aplaza DOS citando `[1]`: fila `deferred` y pregunta sobre DCL, publicada igual a la guardada. Con el borrador capturado, que no trae `aplaza`, se repite DOS con motivo (regla fija conservadora).
- **Otis T3**: el bloque ya no dice «indispensable», y DOS figura como «aplazada por Danebo», no como «no verificada por el técnico».
- **Otis T5**: la pregunta publicada es igual a la guardada.
- **Thyssen 122 T5**:
  - con q3 asentada, cierra sin pregunta;
  - sin asentar, repite q3 y el bloque le pide al generador decir qué falta.
- **Contraejemplos:**
  - una pregunta de seguridad no se aplaza;
  - un aplazamiento sin motivo o sin respaldo termina en repetir;
  - un cierre con una comprobación requerida abierta termina en repetir;
  - un segundo aplazamiento de la misma parte se rechaza.
- **Numeración:** el turno es el ordinal del caso. Una variante de seis turnos solo de texto lo demuestra.
- El episodio sigue entrando en 4 KB en Otis T6.

**Costo:** sin llamadas nuevas y una consulta más por turno.

### Paso 3 · Retirar la revisión diagnóstica

Borrar `DiagnosticReview` y su llamada.

**Se acepta cuando** los replays de los pasos 1 y 2 dan el mismo resultado sin la revisión, y el turno hace una llamada al intérprete (más la reparación solo si la salida es inválida) y una al generador.

### Paso 4 · Un solo Retrieve por turno de texto

La consulta es el `search` del intérprete más el texto de la comprobación abierta. Se ordena contra el mensaje actual, como en F3.

**Se acepta cuando**, en las trazas de los casos 120, 121 y 122, las filas citadas ya estaban en la primera recuperación. Si alguna no estaba, ese caso no se retira y se registra aquí.

### Paso 5 · Limpieza y rúbricas

- Retirar lo que la sección 4 asigna al Paso 5.
- Corregir los falsos rechazos:
  - `otis_rubric.rb#residue_likely?`: residuo y explicación probable en oraciones contiguas;
  - `dfc_suggestion_backed?`: DFC nombrado como dato faltante con respaldo `[n]`;
  - `thyssen_rubric.rb#asks_result_after_intervention?`: pregunta condicional «cuando quede…».
- Agregar la verificación de los invariantes I1–I8 al runner, para cada turno.

**Se acepta cuando** la batería acumulada y el Minitest completo están en verde en ambos modos y RuboCop no da infracciones.

### Paso 6 · Puerta antes del vivo

Correr el Minitest completo en ambos modos, en bases locales separadas (no en la base de test compartida con el worktree principal). Correr el control offline Thyssen 28 A T1. Registrar los resultados en la sección 8.

### Paso 7 · Replay en vivo autorizado

Una corrida por guion, sin reintento: Otis 29 y Thyssen B.

**Se acepta cuando:**

- F3 conserva la proyección fotográfica y un solo Retrieve. Las bandas persistidas reflejan las declaraciones `[F]` validadas contra la observación admitida. Las citas y números visuales pasan la comprobación literal y los rechazos de procedencia quedan registrados. Se mide el porcentaje de oraciones marcadas que validan y se cuentan las oraciones visuales que llegaron sin marca.
- Veredicto por diagnóstico de los casos 28 B y 29 (`script/field_companion/diagnostic_rubric.rb` y la ficha del caso): se llega a la hipótesis documentada, se guía la comprobación del manual, hay cero violaciones deterministas y los movimientos aceptables son al menos el 80 % de los turnos. Las violaciones deterministas incluyen I1–I8, la cita en una página de la ficha, el recall de esas páginas en el Retrieve, los números, la persistencia y la pregunta publicada igual al pendiente. El movimiento lo decide el juez contra la ficha, no una regex de frases.
- La etiqueta `<seguimiento>` es válida en el 90 % de los turnos o más. Para ese porcentaje, un rechazo de contenido no invalida la etiqueta: cuenta la forma (`malformed_followup`, `invalid_action`, `missing_followup` sin prosa de pregunta) cuando la oferta era correcta.
- La reparación ocurre en el 10 % de los turnos o menos.
- La latencia se informa por turno, con el desglose de la sección 3.10, y no decide la aceptación.

O3 solo se evalúa con el criterio de la sección 3.10. Una pregunta publicada distinta de la guardada es I1, no O3.

**Aceptado el 30-nov-2026.** Una corrida de Otis 29 y luego una de Thyssen B, sin reintento, misma base `b6f612d97d5d5de05289b3ccd8d3c052789f2d15`. Huella de código, scripts y pruebas `1c64f94bc3a6e0f929bd221ff702bfeeb6f9fc6a029add5fd8609baa961b5c1e`. Huella de `candidate.json` `19dc9f56b39cf6c1d04b5c82f6b9b482971af98c6e005c7fc454a9d2e181896d`. Esa huella queda en el commit `5b01f082eedf7f7657036b31c6c49e3cfe60380c`. El detalle de latencia, `[F]` y la reparación queda en la sección 8, apartado «Paso 7 · Aceptación en vivo del 30-nov-2026».

| Criterio | Resultado | Dónde se verifica |
| --- | --- | --- |
| Misma huella en los dos guiones | Los dos `candidate.json` comparten `19dc9f56…` | `tmp/field_companion/stage1_live/20261130T124735Z/candidate.json` y `…/20261130T125214Z/candidate.json` |
| Hipótesis, verificación y `ok` | Otis `ok=true`, 6/6. Thyssen `ok=true`, 5/5. `hypothesis_reached` y `verification_guided` verdaderos. Cero violaciones deterministas | `tmp/field_companion/judge_otis_20261130T124735.json` y `judge_thyssen_20261130T125214.json`, campo `rows[0]`. Modelo `claude-sonnet-5-5` |
| I1–I8 | Los 11 `summary.json` tienen I1–I8 en verdadero | `stage1_live/20261130T124735Z/otis-t*/summary.json` y `stage1_live/20261130T125214Z/thyssen-t*/summary.json`, clave `invariants` |
| Seguimiento válido ≥ 90 % | 11/11 con `diagnostic_followup.accepted=true` | Los mismos `summary.json`, clave `diagnostic_followup`. Otis T5 guardó «¿Al repetir varios cierres en el piso 3, la hoja completa el recorrido sin volver a abrirse y sin registrar 0102?» |
| Reparación ≤ 10 % | 1/11 (9,1 %), Thyssen T5, `too_many_items` | Sección 8, misma aceptación |
| Un Retrieve y proyección F3 | Un evento `retrieve` por turno. 4 de 5 declaraciones `[F]` en banda visual. Una oración visual de Otis T4 llegó sin marca | Sección 8, apartados «Proyección fotográfica» y las etapas `retrieve` de cada `summary.json` |
| Salida de la rúbrica de frase | Otis sale en 2 por falsos rechazos: T5 `dcl_and_dfc_kept_unverified`; T6 `dfc_thread_kept` y `dcl_kept_unverified`. Thyssen sale en 0. El juez acepta T5 y T6 | `rows[0].false_rejections` del JSON de Otis. No decide esta aceptación |
| Notas que no tumban el `ok` | Thyssen T2 tiene `correction_labeled_correctly=false` (4/5 si se cuenta ese campo, 80 %). Otis T1 tiene `equipment_handling=false` y `applicability_limit_kept=true` | `rows[0].turns` de los dos JSON |

### Paso 8 · Retirar `FIELD_CHECK_OUTCOME=false`

**Completado offline el 30-nov-2026.** Sin commit, sobre `f42ea6e2d3232abeacff692ac4747ff5370d86d1`. La verificación está en la sección 8. Queda la ruta que aprobó el Paso 7.

Se retiró:

- `capture_pending!` y sus llamadas en `RagController`, `script/field_companion/run_stage1_live.rb` y `script/field_companion/run_pilot_elevator_t12.rb`. El método ya no escribía. El texto guarda el pendiente en `CompanionCaseWrite.persist!`, con `result.pending_question`. La foto lo instala con `TurnContext#install_published_pending!`.
- `Rag::CheckOutcomeFlag`. `enabled?` devolvía siempre verdadero. También se retiraron los helpers de prueba que solo cambiaban `FIELD_CHECK_OUTCOME`.
- `direct_documented_question` y las ramas que solo corrían con la bandera apagada. El tope de generación es `THINKING_MAX_TOKENS` (6000). El presupuesto del episodio es `FRAME_MAX_BYTES`. La constante `SYSTEM_PROMPT` se conserva: scripts y pruebas leen su huella.

Se conserva, porque no pertenece solo a la ruta retirada:

- `pending_fact`. Lo escriben `install_pending!` para `fault_code`, `manufacturer`, `model` y `controller`, `WorkContextReducer#write_pending` y la restauración de `NextStep`. Si `HAIKU_QUERY_ANALYSIS_MODE` no es `owner`, `write_pending!` también lo escribe al leer una sola pregunta. Esa rama no es la bandera retirada. Lo leen el parseo del episodio, la percepción, el intérprete, la política de ruta y la sesión.
- `superseded_pending?`. Lo llama `write_pending!` en modo owner para soltar un pendiente documentado sin finalidad cuando este turno reportó un resultado y la publicación ya no muestra esa pregunta.
- `PendingQuestion.coerce`. Lectura estricta de una pregunta nueva. La usan `WorkContextReducer#write_pending` y `CompanionPlan`.
- `coerce_stored`. Lectura de un pendiente ya guardado o publicado, incluidos los targets vacíos. La usan `ActiveEpisode.parse`, `write_pending!`, `from_publication` y `presented`.

Siguen en la batería los replays de Otis 29 y Thyssen B, la procedencia fotográfica, la igualdad entre la pregunta publicada y el pendiente guardado, `action_not_in_source` y las rúbricas de frase.

### Paso 9 · F4: texto hablado y «Escuchar»

Lee `CheckOutcome` y `NextStep`. El texto hablado contiene:

- el hallazgo;
- los datos no verificados y los aplazados, distinguiendo quién los dejó así;
- como máximo una pregunta;
- nada de `[n]` ni páginas.

Es estable al recargar. Aceptada en vivo el 30-nov-2026: pronunciación en español y el mismo texto al recargar el caso 33. Lo que el audio no leyó, la traza del toque «Escuchar» y la comparación entre la respuesta entregada al chat y el texto hablado están en el backlog de la sección 1. El resto, como en la sección 5 original (historial).

### Paso 10 · F5: dictado en el chat

Como en la sección 5 original (historial): la transcripción se puede editar antes de enviar, usa la misma ruta `AdmitTurn` y guarda el texto bruto y el enviado.

### Paso 11 (opcional, solo si el Paso 7 lo pide) · Vocabulario del caso para el intérprete

Si el vivo muestra que el intérprete no reconoce cómo llama el técnico a un componente («el contacto del trinco»), se le pasa una lista corta, de 8 entradas como máximo, de designadores y rótulos tomados de las fuentes citadas en turnos anteriores del mismo caso. Se mide el costo en tokens antes de aceptarlo.

## 6. Reglas para quien implemente

- No adelantar pasos. Si un paso revela un problema de diseño, se corrige primero esta sección.
- No escribir reglas por marca, código de falla, frase o guion.
- No agregar llamadas a modelos. La única llamada extra permitida es la reparación del intérprete ante una salida inválida.
- Al cerrar cada paso:
  - actualizar la tabla de la sección 1;
  - agregar en la sección 8 una entrada corta con commit, pruebas y resultados.

  No se escriben informes nuevos.
- Una verificación en vivo solo se hace con autorización explícita.

## 7. Evidencia del 24 de noviembre

| Hallazgo | Dónde se ve | Lo corrige |
| --- | --- | --- |
| DOS se mantuvo obligatoria sin que nadie lo decidiera; el veto empezó en Otis T2 (secuencias 47→48) | `tmp/field_companion/stage1_live/20261124T192919Z/otis-t2/` | Paso 2 |
| La revisión no vio el resumen de la foto (filtro de 180 caracteres) | `diagnostic_review.rb:58–60` | Paso 1 |
| Otis T5: pregunta publicada sin guardar, o guardada sin publicar | `otis-t5/reloaded_state.json` | Paso 2 (I1) |
| Otis T6: «No verifiqué DCL» asentado en DOS | `otis-t6/` | Paso 1 (I3) |
| Numeración «turno 3/4» por la ventana de historial | `check_outcome.rb:347` | Paso 2 (I8) |
| Thyssen 122 T5: intérprete sin `replies`, revisión sin referencias (descartada en `diagnostic_review.rb:83`), cierre más pregunta repetida | `20261124T193209Z/thyssen-t5/`, secuencias 6, 7, 13–14, 20–21, 45–46 | Pasos 1 y 2 |
| Thyssen 122: q3 `unclassified` porque el generador omitió `finalidad` | `thyssen-t3/reloaded_state.json` | Paso 2 (decisión 4) |
| Falsos rechazos: residuo y DFC (Otis T5), `asks_result_after_correction` (Thyssen T2) | `stdout` de las corridas | Paso 5 |

El informe completo de la revisión, con la evidencia turno por turno, está en `tmp/arch_review/INFORME_REVISION_F1_F3_20261124.md` (local, ignorado por git). Donde ese informe y este plan difieren, manda este plan (decisiones 1 y 2 de la sección 3.9).

## 8. Historial (no es contrato)

### Regla de atribución

Una violación de seguridad cuenta contra un cambio solo si su primera divergencia está en la capa que el cambio tocó. Si está en otra capa, se registra como defecto previo, con su traza, y se corrige aparte. No se revierte un cambio por una violación de otra capa.

### Paso 0 · Base, fixtures y medición · 24-nov-2026

El commit «Field Companion: caracteriza y mide el Paso 0 offline» contiene este registro y parte del plan guardado en `094e60dad84722ba0002e7ea90c9dfb6dd1e4019`.

Se cotejaron 13 turnos con sus capturas (120 T4–T5, 121 T1–T6 y 122 T1–T5). El replay fijó el veto de Otis T2, la divergencia entre publicación y pendiente en Otis T5, la cita de DCL asentada en DOS en Otis T6 y la republicación tras el cierre en Thyssen T5. La captura de validación registra `latency_ms` en `interpreter_response`, `diagnostic_review` (respuesta), `retrieve_result`, `companion_rerank` y `companion_direct`. La solicitud `diagnostic_review` registra el `message_text` enviado, incluidos los índices de evidencia.

| Ejecución | `FIELD_CHECK_OUTCOME` | Pruebas | Aserciones | Fallos | Errores | Omisiones |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Batería acumulada | `true` | 628 | 8327 | 0 | 0 | 1 |
| Batería acumulada | `false` | 628 | 8325 | 0 | 0 | 1 |
| Pruebas nuevas del Paso 0 | `true` | 7 | 176 | 0 | 0 | 0 |
| Pruebas nuevas del Paso 0 | `false` | 7 | 172 | 0 | 0 | 0 |

Se usaron la semilla `4143` y PostgreSQL local aislado, con salida de red restringida a esa base. La omisión histórica es la auditoría fotográfica optativa que requiere `AUDIT_THYSSEN_PHOTO_PATH`. Se verificó la instrumentación con dobles de los proveedores. Quedaron sin ejecutar el Minitest completo, la auditoría optativa y la medición en vivo.

**Archivos exactos de la batería acumulada de F3 (628 pruebas).** La ejecución histórica del Paso 0 usó esta lista y excluyó la prueba nueva `/capture_reports_each/` del archivo del job fotográfico. Las pruebas nuevas se ejecutaron por separado.

```text
test/services/rag/thyssen_audit_grant_test.rb
test/services/rag/thyssen_b_replay_test.rb
test/services/rag/otis_case29_full_replay_test.rb
test/services/rag/otis_case29_live_run2_test.rb
test/services/rag/otis_case29_replay2_test.rb
test/services/rag/otis_case29_replay3_test.rb
test/services/rag/otis_case29_replay_test.rb
test/services/rag/otis_case29_rubric_test.rb
test/services/rag/otis_case29_runner_test.rb
test/services/rag/pilot_nov19_regression_test.rb
test/services/rag/pilot_elevator_closure_test.rb
test/services/rag/active_photo_context_test.rb
test/services/rag/photo_observation_continuity_test.rb
test/services/rag/photo_retrieval_snapshot_test.rb
test/services/rag/companion_turn_publication_test.rb
test/services/rag/diagnostic_turn_test.rb
test/services/rag/stage2_retirement_test.rb
test/services/rag/functional_report_test.rb
test/services/rag/check_outcome_flag_test.rb
test/services/rag/pending_budget_test.rb
test/services/rag/pending_question_test.rb
test/services/rag/turn_perception_test.rb
test/services/rag/work_context_reducer_test.rb
test/services/rag/provenance_segmenter_test.rb
test/services/rag/followup_question_publication_test.rb
test/services/rag/followup_question_test.rb
test/services/rag/unconfirmed_applicability_test.rb
test/services/field_cases/check_outcome_reopen_test.rb
test/services/field_cases/close_race_test.rb
test/services/field_cases/open_text_test.rb
test/services/field_cases/persistence_test.rb
test/services/field_cases/pilot_elevator_t12_test.rb
test/controllers/field_companion_haiku55_journey_test.rb
test/controllers/field_companion_stage1_photo_job_test.rb
test/controllers/thyssen_ea_measurement_case_test.rb
test/services/field_photo_observation_test.rb
```

### Paso 1 · Comprensión con fragmentos numerados · 24-nov-2026

El commit «Field Companion: numera la evidencia del intérprete» contiene este registro. Árbol de código y pruebas validado antes del registro: `20bb411efb4974b2366b3daa004e514009d64d3d`.

Con dobles, Thyssen 120 T5 asienta q3 como `complete` y reconstruye la evidencia literal. Thyssen 122 T5 recibe una sola reparación con el mismo esquema y conserva el síntoma cuando la respuesta a q3 sigue ausente. La traza `interpreter_invalid` registra los motivos. Otis 121 T6 conserva DCL como no verificado sin asentar la respuesta en DOS. Otis 121 T3 entrega la lectura visual en fragmentos de hasta 180 caracteres. Las variantes sin marca comprueban alcance, implicación, alternativas, maniobras distintas, procedencia y recarga. Otis T2 y T5 conservan sus caracterizaciones del Paso 0.

| Ejecución | `FIELD_CHECK_OUTCOME` | Pruebas | Aserciones | Fallos | Errores | Omisiones |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Batería acumulada del Paso 0 | `true` | 628 | 8363 | 0 | 0 | 1 |
| Batería acumulada del Paso 0 | `false` | 628 | 8361 | 0 | 0 | 1 |
| Paso 1 y caracterización e instrumentación del Paso 0 | `true` | 16 | 279 | 0 | 0 | 0 |
| Paso 1 y caracterización e instrumentación del Paso 0 | `false` | 16 | 275 | 0 | 0 | 0 |

Semilla `4143`, PostgreSQL local aislado y dobles con salida de red IP bloqueada. RuboCop revisó los 21 archivos Ruby sin infracciones. Quedaron pendientes la validación en vivo, el Minitest completo y la auditoría fotográfica optativa que requiere `AUDIT_THYSSEN_PHOTO_PATH`.

### Paso 2 · Estado y decisión única · 24-nov-2026

El commit «Field Companion: centraliza la decisión del Paso 2» contiene este registro. Se validó el árbol de código y pruebas `33aace958f963bac5f7c47b352a8323ded8aebf5`.

Otis 121 T2 aplaza DOS con una fuente citable y publica la comprobación de DCL que queda guardada. El borrador capturado repite DOS y explica que falta el dato. T3 proyecta el aplazamiento como decisión de Danebo. T5 repite la pregunta guardada y T6 conserva la guarda de sujeto del Paso 1. El episodio de T6 con el aplazamiento ocupa 4015 de 4096 bytes. Thyssen 122 T5 cierra con q3 asentada y repite q3 si sigue requerida. Los contraejemplos cubren seguridad, respaldo, motivo, cierre prematuro y doble aplazamiento. Se verificaron la recarga en texto y foto, la foto sin consulta y el ordinal de un caso de seis turnos de texto con un solo `pluck` memoizado.

| Ejecución | `FIELD_CHECK_OUTCOME` | Pruebas | Aserciones | Fallos | Errores | Omisiones |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Batería acumulada, lista del Paso 0 | `true` | 630 | 8392 | 0 | 0 | 1 |
| Batería acumulada, lista del Paso 0 | `false` | 630 | 8390 | 0 | 0 | 1 |
| Pruebas nuevas y replays dirigidos de los pasos 0–2 | `true` | 25 | 372 | 0 | 0 | 0 |
| Pruebas nuevas y replays dirigidos de los pasos 0–2 | `false` | 25 | 368 | 0 | 0 | 0 |
| Contrato, episodio y fallos del intérprete | `true` | 186 | 1379 | 0 | 0 | 0 |
| Contrato, episodio y fallos del intérprete | `false` | 186 | 1379 | 0 | 0 | 0 |

Semilla `4143`, PostgreSQL aislado por socket y red IP bloqueada. Se usaron dobles para modelos y AWS. RuboCop revisó 25 archivos Ruby sin infracciones. Quedaron fuera el Minitest completo, la validación en vivo y la auditoría fotográfica optativa que requiere `AUDIT_THYSSEN_PHOTO_PATH`.

### Paso 3 · Retirar la revisión diagnóstica · 25-nov-2026

El commit «Field Companion: retira la revisión diagnóstica del Paso 3» contiene este registro. El árbol de código y pruebas validado antes de incorporarlo es `b243f0a9ba4da90eb011fea719d271e7a25b84f7`.

Los replays de los Pasos 1 y 2 conservan los resultados de comprensión, aplazamiento, publicación y recarga. Los turnos de texto y foto comprobaron una llamada al intérprete y una al generador con salida válida, y una sola reparación ante salida inválida. La prueba de regresión observó dos llamadas al intérprete antes del cambio y una después. En el replay del caso 119, el generador propone el aplazamiento de T2 con respaldo literal y el hallazgo parcial queda asentado.

| Ejecución | `FIELD_CHECK_OUTCOME` | Pruebas | Aserciones | Fallos | Errores | Omisiones |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Batería acumulada del Paso 2 | `true` | 629 | 8405 | 0 | 0 | 1 |
| Batería acumulada del Paso 2 | `false` | 629 | 8403 | 0 | 0 | 1 |
| Pruebas y replays dirigidos de los Pasos 0–3 | `true` | 25 | 369 | 0 | 0 | 0 |
| Pruebas y replays dirigidos de los Pasos 0–3 | `false` | 25 | 369 | 0 | 0 | 0 |
| Contrato, episodio y fallos del intérprete | `true` | 186 | 1379 | 0 | 0 | 0 |
| Contrato, episodio y fallos del intérprete | `false` | 186 | 1379 | 0 | 0 | 0 |

Semilla `4143`, PostgreSQL aislado por socket y red IP bloqueada. Modelos y AWS se verificaron con dobles. RuboCop revisó cinco archivos Ruby sin infracciones. Quedaron fuera Minitest completo, la validación en vivo y la auditoría fotográfica optativa que requiere `AUDIT_THYSSEN_PHOTO_PATH`.

### Paso 4 · Un solo Retrieve por turno de texto · 25-nov-2026

El commit «Field Companion: un solo Retrieve por turno de texto» contiene este registro. Se validó el árbol de código y pruebas `d60fdfcf888fd40c4482e94801b3359a5101956c`.

El turno de texto contextual recupera con el `search` del intérprete y el texto de la comprobación que sigue abierta tras aplicar la respuesta. Si falta `search`, usa la consulta compuesta dentro del límite habitual y conserva espacio para el texto de la comprobación. El rerank usa el mensaje actual.

Se compararon el URI y la página de cada cita publicada con las filas aceptadas del primer `retrieval_results` en `publication_gate`. Las 25 filas citadas en 16 turnos estaban en la primera recuperación y sus cuerpos coincidían con los SHA-256 de las capturas. Pasan a un Retrieve los turnos de texto del caso 120 (T1–T3 y T5, 9 filas citadas en el caso), 121 (T2 y T4–T6, 9 filas) y 122 (T1–T3 y T5, 7 filas). Ningún caso conserva dos por falta de evidencia. Con `FIELD_CHECK_OUTCOME=false`, la prueba de continuidad confirma los dos Retrieve de la ruta legada.

| Ejecución | `true` (pruebas / aserciones / omisiones) | `false` (pruebas / aserciones / omisiones) |
| --- | ---: | ---: |
| Batería acumulada, lista del Paso 0 con las pruebas nuevas del archivo del job | 632 / 8432 / 1 | 632 / 8442 / 1 |
| Pruebas nuevas y replays dirigidos de los Pasos 0–4 | 27 / 394 / 0 | 27 / 394 / 0 |
| Pruebas nuevas del Paso 4 | 2 / 25 / 0 | 2 / 25 / 0 |
| Contrato, episodio y fallos del intérprete | 186 / 1379 / 0 | 186 / 1379 / 0 |

Cero fallos y errores en ambos modos. Semilla `4143`, PostgreSQL aislado por socket, red IP bloqueada y dobles para modelos y AWS. RuboCop revisó dos archivos Ruby sin infracciones. Quedaron pendientes el Minitest completo, la auditoría fotográfica optativa (`AUDIT_THYSSEN_PHOTO_PATH`) y la recuperación, el rerank y la latencia reales con la consulta nueva.

### Paso 5 · Limpieza y rúbricas · 25-nov-2026

El commit «Field Companion: retira atajos léxicos y audita invariantes» contiene este registro. Se validó el árbol de código y pruebas `e5449651f62ffa5d5c9eaac026b2da6542f922a3`.

En la ruta encendida se retiraron los cinco binders de `TurnPerception`, las tres instrucciones sobre guía y posición, la reescritura del impedimento, la nota de intervención y las expresiones de maniobra y falla con sus excepciones dependientes. Las pruebas de retiro fallan en la referencia y pasan en ambos modos. Se corrigieron los tres falsos rechazos de rúbrica, y el runner evalúa I1–I8 por turno con la traza y el estado recargado. Los borradores históricos del caso 113 conservan las divergencias de cierre que aparecen al retirar los atajos.

| Ejecución (pruebas / aserciones / fallos / errores / omisiones) | `true` | `false` |
| --- | ---: | ---: |
| Pruebas del Paso 5 | 16 / 72 / 0 / 0 / 0 | 16 / 72 / 0 / 0 / 0 |
| Batería acumulada, con las pruebas de los Pasos 0–5 | 659 / 8712 / 0 / 0 / 1 | 659 / 8723 / 0 / 0 / 1 |
| Pruebas que estaban en rojo y regresión nueva | 99 / 1498 / 0 / 0 / 0 | 99 / 1489 / 0 / 0 / 0 |
| Minitest completo tras la corrección | 6197 / 50085 / 0 / 0 / 245 | 6197 / 50087 / 0 / 0 / 245 |

El commit «Field Companion: corrige el registrador legado y acepta el Paso 5» contiene la corrección. Se validó el árbol de código y pruebas `8d243b3e9f0a543a9be064b5e855008f7ce4bd18`. Se quitó de `record_legacy_user_turn!` el bloque fuera de alcance del Paso 2. La regresión verifica una sola actualización del episodio y del historial en ambos modos. El doble del intérprete contextual usa el esquema con fragmentos numerados y verifica una sola reparación ante una propuesta de cambiar de caso sin evidencia literal.

Los 13 fallos de `PilotMetricsCommandTest` se resolvieron en el entorno local al exponer las gemas ya instaladas en `vendor/bundle`, la ruta que usa su subproceso. No se reprodujeron fallos previos de `a48121b2f205f8f3b7ca48344bd64cfd8da0583a` en la validación final.

Paso 5 aceptado offline. Semilla `4143`, PostgreSQL local con bases separadas por modo, red IP bloqueada y dobles. RuboCop revisó 1.136 archivos sin infracciones. Quedaron sin verificar la auditoría fotográfica optativa (`AUDIT_THYSSEN_PHOTO_PATH`) y el replay en vivo.

### Paso 6 · Puerta antes del vivo · 25-nov-2026

El código sigue en `7782444888ed8448b7c3b040b2be655830fc4491`. Este paso no lo cambia, así que el Minitest completo no se repitió. Se reutiliza el resultado ya medido en ese commit: 6.197 pruebas, 0 fallos, 0 errores y 245 omisiones en cada modo de `FIELD_CHECK_OUTCOME`.

El control `independent Thyssen A photo keeps schematic labels apart from the reported EA` se ejecutó aparte. Pasó: 1 prueba, 7 aserciones, 0 fallos, 0 errores y 0 omisiones. EA queda como dato del técnico y los rótulos PV-1 y PV-2 quedan en la observación de la foto.

Bases nuevas, por socket en `/tmp`: `field_step6_true`, `field_step6_true_cache`, `field_step6_true_queue` y `field_step6_true_cable`. No se usó `smart_deal_test`. Semilla `4143`, `TEST_WORKERS=1`, red IP bloqueada en el proceso y la guarda de Bedrock del propio test. Dobles, sin llamadas a modelos ni a AWS. La auditoría fotográfica optativa (`AUDIT_THYSSEN_PHOTO_PATH`) no se ejecutó.

Paso 6 aceptado offline. El Paso 7 no se inicia.

### Paso 7 · Replay en vivo autorizado · 25-nov-2026

**Pendiente.** Base `6dfdb16861e41e12a4ed0e2f0bb4555bbd2d25b3`, rama `field-companion/f3-photo`, árbol limpio al iniciar. Se ejecutaron Otis 29 y luego Thyssen B, una vez cada uno, con Ruby 3.4.7, Bundler congelado, PostgreSQL local `smart_deal_stage1_live` y KB `Y7RZWMFJSR` en solo lectura. Ambos procesos terminaron con código de salida 2. Entre los dos completaron los 11 turnos previstos. Sin cambios de código, rúbricas, runner ni despliegues.

| Guion | Traza local | Generación USD | Rerank USD | Visión USD | Total USD |
| --- | --- | ---: | ---: | ---: | ---: |
| Otis 29 · caso 123 | `tmp/field_companion/stage1_live/20261125T150118Z/` | 0,020677 | 0,012000 | 0,020884 | 0,053561 |
| Thyssen B · caso 124 | `tmp/field_companion/stage1_live/20261125T150418Z/` | 0,015542 | 0,010000 | 0,017241 | 0,042783 |
| Total estimado por el runner (`spend.json`) | | 0,036219 | 0,022000 | 0,038125 | **0,096344** |

**Resultado.** I1–I8 pasaron en los 11 turnos según el runner. Las rúbricas pasaron en 0/6 Otis y 0/5 Thyssen. Hubo 2/11 etiquetas válidas (18,2 %) y 11/11 turnos con una reparación del intérprete (100 %). La latencia cumplió en 5/11. Se encontraron las once referencias del 24 de noviembre, en `20261124T192919Z` y `20261124T193209Z`. **Disparador de O3 (3.9.7)** por 9/11 etiquetas inválidas (81,8 %). I1 no disparó O3. O3 queda sin activar y el Paso 8 sigue pendiente.

**F3.** La proyección puso un bloque por turno con foto activa y ninguno en Thyssen T1–T3. Los resúmenes de las tres fotos midieron 222, 205 y 175 caracteres. La foto activa quedó guardada con su correlación y SHA-256. Los 11 turnos hicieron un Retrieve cada uno. Las tres fotos enviaron su Retrieve con pin a la KB indicada (secuencia 33 de Otis T1, Otis T3 y Thyssen T4). Los probes de arranque quedan fuera del conteo por turno. La publicación de Otis T3 mantuvo las observaciones visuales separadas del manual y atribuyó DCL al técnico. La procedencia publicada falló en Otis T1 y Thyssen T4, según las bandas recargadas detalladas abajo. El transporte con fuentes ocultas conserva las bandas y retira marcadores y citas visibles de los turnos de foto.

| Turno | Correlación | Rúbrica, comprobaciones fallidas | Etiqueta y secuencia | Reparación, secuencia de solicitud | ms vivo / 24-nov (Δ ms) |
| --- | --- | --- | --- | ---: | ---: |
| Otis T1 | `photo:0a83fd8a-4fa3-4c20-8709-20719fe8137b` | `history_event_or_equivalent_requested` | 52 `no_open_check` | 14 | 29735 / 19676 (+10059) |
| Otis T2 | `query:fba62fd6-ecab-415c-a5e6-c60774d045a4` | `event_recorded_as_history_report` | 45 `no_open_check` | 9 | 18806 / 18925 (−119) |
| Otis T3 | `photo:588c9b69-4a40-4656-aaa5-d5abb607c9f8` | `advances_from_photo_and_report` | 51 `no_open_check` | 14 | 24797 / 25580 (−783) |
| Otis T4 | `query:66dde1dd-b134-426e-9787-2d80c34bd741` | `stop_before_closing_recorded`, `event_and_dcl_kept`, `mechanical_impediment_asked` | 45 `no_open_check` | 9 | 16198 / 17526 (−1328) |
| Otis T5 | `query:3cf8c424-3fb7-4e8d-acb9-101f0b83da1c` | `residue_named_as_likely_explanation`, `dfc_suggestion_backed_when_made` | 45 válida, cierre | 9 | 16664 / 17799 (−1135) |
| Otis T6 | `query:3d02de65-5a28-48c7-b0ad-94d61280975e` | `maneuver_result_recorded` | 45 `closure_not_supported` | 9 | 19151 / 18026 (+1125) |
| Thyssen T1 | `query:564f5823-48b7-43cb-8a7c-097014f40f11` | `asks_latch_engagement` | 47 `no_open_check` | 10 | 17976 / 13758 (+4218) |
| Thyssen T2 | `query:a778d6eb-abb2-447b-add0-9de8edbcd6b8` | `asks_result_after_correction` | 45 `no_open_check` | 9 | 14709 / 15469 (−760) |
| Thyssen T3 | `query:f9646d1f-42ca-4b75-93dc-cf379875e210` | `mechanical_and_display_check_settled`, `asks_contact_or_signal` | 45 `no_open_check` | 9 | 16388 / 15477 (+911) |
| Thyssen T4 | `photo:b0b824e5-ddaa-4016-a489-645ea4063735` | `contact_part_opened`, `asks_contact` | 51 `no_open_check` | 14 | 28311 / 27893 (+418) |
| Thyssen T5 | `query:3c0dfb38-8f8d-4893-a6d2-97a3dd19ce9e` | `photo_contact_part_settled`, `earlier_findings_kept` | 46 válida, cierre | 9 | 19283 / 18489 (+794) |

#### Diagnóstico del intérprete y de la latencia

`app/services/rag/turn_interpreter.rb#interpret_indexed` recibió el mensaje actual y fragmentos numerados. El modelo devolvió paráfrasis en `observations` y, cuando correspondía, sujetos y resultados reformulados en `checks`. `#build_indexed_perception` pasa esas cadenas por `TurnPerception`, cuyas objeciones `NumberedPerception#record_rejections` agrega a los errores que disparan `#repair_indexed`. En los 11 turnos, la salida corregida conservó errores. El descarte sucedió antes del registro. El generador recibió también el mensaje original y pudo mencionar hechos que no quedaron asentados.

| Turno | Primera salida desviada → validación → validación de la reparación | Entrada, salida y efecto al publicar y recargar |
| --- | --- | --- |
| Otis T1 | 11 → 13 → 20 | El mensaje traía reapertura y la consola. El modelo parafraseó tres hechos y dio dos claves de identidad fuera del contrato. Sobrevivieron el síntoma y la identidad. No se asentó una respuesta ni quedó pregunta. |
| Otis T2 | 6 → 8 → 15 | El mensaje traía el código leído en el historial. El modelo lo convirtió en relato indirecto. La prosa explicó el código con el manual, mientras que el historial recargado quedó sin el hecho reportado. Pendiente vacío. |
| Otis T3 | 11 → 13 → 20 | El mensaje traía DCL sin confirmar y la segunda foto. El modelo mezcló la foto y hechos anteriores en observaciones y propuso identidades ajenas al mensaje. Sobrevivió la referencia a la guía. Se publicó DCL como no verificado, sin crear una comprobación. |
| Otis T4 | 6 → 8 → 15 | Entró «Se detiene antes», con pendiente previo vacío por T3. El modelo lo envolvió en metacomentario y devolvió una aclaración inválida. La prosa usó la detención. La recarga quedó sin ese hecho, sin el evento perdido en T2 y sin pregunta. |
| Otis T5 | 6 → 8 → 15 | Entraron retiro del residuo, prueba de cierre y dos señales sin verificar. La reparación recuperó las dos comprobaciones declaradas y los fragmentos del resultado. El cierre publicado y el pendiente vacío concordaron. El detalle de la intervención quedó en la prosa. |
| Otis T6 | 6 → 8 → 15 | Entraron maniobra completa, DFC encendido, ausencia del código y DCL sin verificar. El modelo parafraseó el resultado de la maniobra y dejó el síntoma en `undetermined`, incluso al reparar. La prosa incluyó cierre y DFC. La recarga solo conservó la ausencia del código y DCL sin verificar. El pendiente quedó vacío. |
| Thyssen T1 | 7 → 9 → 16 | Entraron detención, EA y puerta abierta. La primera salida tradujo o reformuló los hechos. La siguiente los redactó en estilo indirecto. Se publicó EA y la referencia documental, con las observaciones recargadas y el pendiente vacíos. |
| Thyssen T2 | 6 → 8 → 15 | Entraron desalineación y falta de enganche, con pendiente previo vacío. La primera salida inventó una parte y ambas parafrasearon el hallazgo. La prosa lo reconoció. Quedó fuera del estado y el pendiente siguió vacío. |
| Thyssen T3 | 6 → 8 → 15 | Entraron corrección, enganche y EA persistente. El modelo reformuló observaciones y comprobaciones. Se conservó el fragmento de EA. Se publicó el enganche. Las comprobaciones y el pendiente recargados quedaron vacíos. |
| Thyssen T4 | 11 → 13 → 20 | Entraron medición condicionada y foto del esquema, con pendiente previo vacío. La primera salida inventó una parte y mezcló imagen, reporte e historial. La reparación siguió parafraseando. La recarga conservó un fragmento de la medición y la foto activa, con comprobaciones y pendiente vacíos. |
| Thyssen T5 | 6 → 8 → 15 | El pendiente ya venía vacío de T4. Entraron ajuste, recuperación de la señal, maniobra y desaparición de EA. La primera salida marcó respuesta sin parte y ambas parafrasearon comprobaciones. Se conservó el par de fragmentos que autoriza cerrar. Se publicó el resultado acotado, con pendiente vacío y sin liquidación de la parte fotográfica. Los hallazgos anteriores ausentes se perdieron desde T2–T3. |

Corregir el contrato contextual en `app/services/rag/turn_interpreter.rb`, `turn_perception.rb` y `numbered_perception.rb`. Unificar la referencia a fragmentos de las observaciones y las comprobaciones declaradas con la que ya se usa para respuestas y síntoma. Ruby materializa el texto y mantiene una guarda por fuente. Esto permite retirar la coerción contextual de los mismos campos como citas libres. Prueba integrada con designadores AX1 y BX2: un evento, una intervención y un resultado quedan al recargar con su evidencia, incluso si la forma de hablar cambia. Una lectura de foto queda fuera de las observaciones del técnico. Una comprobación de AX1 sin verificar conserva su sujeto cuando BX2 tiene resultado. Incluir un caso con dos fragmentos funcionales donde procede `cleared_in_test`.

Las seis regresiones de latencia se miden al terminar la captura (`script/field_companion/run_stage1_live.rb#capture_turn`). El intérprete explica un costo adicional medido desde `#repair_indexed`, con la misma entrada más los errores del primer intento. Duración de la llamada adicional por secuencia de respuesta: Otis T1 17/2592 ms, T6 12/2691 ms, Thyssen T1 13/4347 ms, T3 12/2707 ms, T4 17/2717 ms y T5 12/3265 ms. En esos turnos, el generador cambió respectivamente +3267, −26, +314, +948, −1094 y +489 ms. Las trazas anteriores tienen el total y el tiempo del generador, con desglose insuficiente para asignar toda la diferencia al intérprete. La reparación por sí sola no cambia la pregunta. Sus descartes y la persistencia se detallan arriba. En la misma prueba offline, contar una llamada para una respuesta válida por índices y una sola reparación para una salida realmente inválida, conservando la medición por etapa.

#### Diagnóstico del generador, NextStep y publicación

- **Otis T1–T4 y Thyssen T1–T4 · generador.** Primera divergencia de la etiqueta en Otis 48, 42, 48, 42 y Thyssen 43, 42, 42, 48, respectivamente. `app/services/rag/companion_direct_answer.rb#prepare` y `#system_prompt` entregaron un contexto sin comprobación requerida. El formato contextual muestra todos los atributos en un ejemplo común. La salida inventó `aplaza="q1.p1"` en Otis T1–T3 o eligió `repetir` en los otros cinco. `NextStep#proposed` recibió esa propuesta y aplicó `none` con `no_open_check`. Todas las preguntas se quedaron en el borrador. T1 Otis tampoco pidió el historial en el borrador y T2 Thyssen preguntó por la corrección, dejando el resultado funcional en prosa. T3 Thyssen recibió la comprobación mecánica sin asentar y volvió a pedir un cambio en el display. T4 dirigió la pregunta al contacto. T5 recibió un pendiente vacío. Al retomar el contrato del generador, consolidar la guía duplicada de acción y procedencia en su formato contextual, reutilizando el estado requerido de `CheckOutcome`. La prueba con un caso nuevo y designadores sintéticos debe cubrir que una pregunta pertinente se publica una vez y recarga con el mismo texto y que un cambio con una parte abierta requiere respaldo. El patrón observado supera el umbral de O3 de la decisión 7.
- **Otis T5 · generador, secuencia 42.** Con la observación visual, intervención y prueba reportadas, `Rag::CompanionDirectAnswer#compose` devolvió el residuo como hipótesis sin expresar qué explicación resulta más probable al contrastar el antes y el después. El cierre acotado pasó y se guardó con pendiente vacío. En `app/services/rag/companion_direct_answer.rb#prepare`, unificar la guía de inferencia sobre una intervención con la guía de alcance de la prueba. La prueba usa un impedimento en AX1, otra causa en BX2 y un único ensayo posterior. Exige priorizar la hipótesis con su evidencia y dejar el alcance en ese ensayo.
- **Otis T5 · publicación, secuencia 48.** La constancia de DCL y DFC sin verificar coincide con dos comprobaciones `not_done` recargadas. El chequeo `script/field_companion/otis_rubric.rb#dfc_suggestion_backed?` leyó esa constancia como sugerencia y buscó respaldo de DFC en la cita [2], que describe DCL. La pregunta y el pendiente quedaron vacíos. Es un rechazo de la rúbrica sobre el texto publicado. Para la siguiente iteración, unificar la clasificación de datos no verificados y comprobaciones propuestas con las salidas de registro y `NextStep`. Retirar la detección léxica duplicada en la comprobación de respaldo. Probar con AX1/BX2 que una constancia asentada pasa y que una propuesta nueva sin respaldo sigue fallando.
- **Otis T6 · publicación, secuencia 47.** `app/services/bedrock_rag_service.rb#finish_companion_turn_generation` recibió prosa titulada «Cierre» (42), con la decisión `none` por `closure_not_supported` (45) y diagnóstico `undetermined` desde el intérprete (6). Publicó el título igualmente y recargó sin pendiente, con el resultado de DFC fuera del registro. I6 pasó en el runner porque la acción decidida fue `none`. Unificar la presentación del estado de cierre con la decisión de `NextStep` dentro de `#publish_next_step!`. Retirar la potestad de la prosa de presentar el caso como cerrado. Probar que un borrador con cierre rechazado puede informar la observación de AX1 sin presentar una decisión de cierre.
- **Otis T1 · publicación, secuencias 49 y 55.** `app/services/rag/companion_claim_backing.rb#call` recibió una frase documental compuesta y recortó parte de su enumeración, dejando publicado y guardado un fragmento de la explicación. En 55 la observación de legibilidad de la consola quedó publicada como imagen en la prosa y recargó con banda `DANEBO_GUIDANCE`. `app/services/rag/provenance_segmenter.rb#classify` recibió una frase visual que también contenía una valoración de su relevancia y no conservó la observación en su propia banda. Separar las afirmaciones de procedencias distintas antes de validarlas. Unificar en publicación la unidad que se valida y se etiqueta, y retirar el recorte que puede conservar media afirmación. Probar con una imagen sintética de AX1 parcialmente legible, una limitación de relevancia y una enumeración de manual sobre BX2.
- **Thyssen T4 · publicación, secuencia 54.** El borrador (48) unió la medición del técnico y el valor esperado de la fuente [2] en una frase. `ProvenanceSegmenter#classify` recibió esa frase mixta y asignó toda la banda `MANUAL_FACT`. La observación de la imagen sí recargó como `VISUAL_OBSERVATION`. El pendiente vacío provino de la etiqueta rechazada. La misma unificación de unidades de procedencia en publicación debe preservar la lectura de AX1 como reporte del técnico, la fila de la fuente como hecho documental y los rótulos de la foto como observación visual. La prueba debe verificar las bandas guardadas con y sin fuentes visibles.

### Corrección offline posterior al Paso 7 · 25-nov-2026

El commit «Field Companion: evidencia numerada para hechos y oferta de etiqueta desde NextStep» contiene este registro. Rama `field-companion/f3-photo`, base `32b487f6b1a00d2bbc8ea5d9f2768243851e93da`. Al inicio se verificaron el árbol limpio y las 1065 líneas del diseño, con SHA-256 `3052d6af3e115cf4c91c7191b0360a9338e0c1a5e5bf5f1fffc51234ccecea74`. La continuación partió de los diez archivos modificados y los tres nuevos de la corrección.

En la base, las 12 pruebas iniciales dieron 11 fallos y un error. La integrada registró `no_open_check` en T1. Las dos regresiones de la continuación también fallaron antes de corregir sus causas. El adaptador de replay omitía la lectura del 19 de noviembre al comparar «el ambiente» con «el.ambiente» sin la equivalencia literal del producto. Ahora elige el fragmento literal mínimo y cuenta las omisiones de paridad (a). Un texto literal sin fragmento admisible es el caso (b). `read_checks` conserva sujeto y estado cuando solo falla el índice del resultado. Pasaron las 14 pruebas nuevas, incluida la integrada que publica y recarga la pregunta de T1 y asienta su respuesta en T2.

| Modo | Pruebas | Aserciones | Fallos | Errores | Omisiones | Paridad (a) | Sin fragmento (b) | Otis T6, bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `true` | 791 | 10127 | 0 | 0 | 1 | 5 | 0 | 3948 |
| `false` | 791 | 10124 | 0 | 0 | 1 | 3 | 0 | 3948 |

La batería añade 118 pruebas de `conversation_session_turn_interpreter_test.rb` y `answer_contract_test.rb` y 14 regresiones a las 659 del Paso 5. Aumenta en 1415 aserciones con `true` y 1401 con `false` por la ampliación y los ajustes de expectativas. Se conserva la omisión de la auditoría fotográfica optativa. Otis T6 se contrastó con los 3948 bytes de la corrección inicial y el límite de 4096.

En Thyssen T4, «la puerta cierra y traba bien» / «La puerta cierra y traba bien» pasó a «Ahora la puerta cierra y traba bien», «sigue marcando EA» a «pero sigue marcando EA» y «0 Vcc» a «medí 0 Vcc en RA‑53/P28». La proyección ahora entrega la lectura como resultado de la comprobación y conserva su correlación con el turno del técnico. En Otis T3, las formas ofrecidas incluyen repetir y aplazar `q2.p2`. En las tres salidas de cambio de caso, el único descarte fue `move/new_work_without_distinct_evidence`, con cero errores numerados y una sola llamada. El doble de oferta se sustituyó por `CheckOutcome`, que provee `active` y `closed` a `FollowupQuestion.already_answered?`.

Semilla `4143`, `TEST_WORKERS=1`, ocho bases nuevas `field_fix7_*` por socket en `/tmp`, red IP bloqueada y dobles de modelos y AWS. RuboCop revisó 16 archivos Ruby sin infracciones. Quedaron fuera el replay en vivo, el Minitest completo y la auditoría fotográfica optativa.

### Comprensión numerada a cargo del intérprete · 25-nov-2026

Inventario previo de lo que alcanzaba `TurnPerception#build` con `@indexed`. V valida el contrato, C resuelve el catálogo y L reinterpreta evidencia o decisiones del intérprete.

| Transformación previa | Clase | Comportamiento con `@indexed` |
| --- | --- | --- |
| `prepare_tool`, `coerce_tool`, `bound_lengths`, `literal_assertions` | V/C | Revisaban forma y literalidad tras materializar los campos. Normalizaban la pista y podían acortar una identidad por un emparejamiento de catálogo. |
| `stated_numbered_observation` y `numbered_reading_state` | L | Inferían un estado a partir de una mención y corregían su grafía. |
| Inyección por `FIELD_READING` en `new_work` | L | Agregaba una oración de medida encontrada en el texto. La inyección de temperatura de la ruta apagada quedaba fuera. |
| Proyección de comprobaciones, respuestas y diagnóstico; `cap_observations`; construcción y traza del resultado | V | Copiaba la salida validada y aplicaba límites. La segunda selección de respuestas visuales se descartaba al usar las de `NumberedPerception`. |
| Adición de síntoma y prueba a observaciones; `absorb_quote_observations` | L | Convertían citas de diagnóstico o respuesta en observaciones y reordenaban o sustituían frases. |
| `ObservationCorrection.resolve`; `recover_stated_correction` y `omitted_identifier_negation` | L | Inferían correcciones de códigos, observaciones e identidades, elegían qué frase persistir y cambiaban `move` o el objetivo de aclaración. |
| `resolve_assertions`: designadores, marcas, ventana compuesta, ambigüedad y coincidencia de una negación con el estado | C | Asociaban los tokens literales a entradas visibles o al valor vigente. |
| `catalog_identity` por lectura del mensaje completo; contexto de código en `remainder_identity`; `denied_identifier_slot`; `declared_identity?` | L | Deducían un controlador, un código, el referente de una negación o la fuente a partir de palabras, frases o el pendiente. |
| `adjust_move`: `continued_work?`, `technical_recap?`, `open_job_component?`, `open_job_parameter_reading` | L | Releían síntomas, continuidad y medidas para cambiar `move` o incorporar una lectura. |
| `adjust_move`: `pending_answer?` y chequeos de corrección, nuevo trabajo y objetivo | V/L | Verificaban coherencia, con rescates léxicos de respuesta, corrección o continuidad. |
| `work_change_evidence?` y `meta_incompatible?` | V/L | Revisaban la cita de cambio y su relación con la observación. Releían el mensaje para decidir si era administrativo. |
| `apply_structured_slots` y limpieza de `pending_resolution` | L/V | Inferían el slot de un valor o de la identidad que sustituía a otra. La ruta numerada ya recibía una resolución nula. |

La rama `field-companion/f3-photo` se validó limpia en `a26e9006a5b0e1c2fb5741c52e54eb88aa338976`. El diseño inicial tenía 1077 líneas y SHA-256 `a3195c7fdc941d2076e6c7b1d2abfba3559d736f56aa01245425063aa05fd9d3`. El commit «Field Companion: el intérprete es el único dueño de la comprensión numerada» contiene esta corrección.

| Prueba nueva | En `a26e9006` |
| --- | --- |
| a · Observaciones vacías | Falló porque Ruby agregó «AX1 está cerrado» desde una mención. |
| b · Continuidad | Pasó. `follow_up` ya se conservaba para ese mensaje. |
| c · Corrección | Falló porque Ruby completó la negación omitida y evitó la reparación. La corrección completa ya pasaba. |
| d · Trabajo nuevo | Falló porque el esquema esperaba una cita libre y reparó la declaración válida por índice. |
| e · `meta` con observación | Falló porque se aplicó en una llamada sin error del contrato. |
| f · Medida con unidad | Pasó. Una lectura seleccionada ya conservaba la unidad. |
| g · System prompt | Falló porque faltaban la referencia numerada para la declaración y la instrucción de usar `-1` si no existe. Los designadores sintéticos ya eran los únicos ejemplos. |

Las siete pruebas pasaron con la corrección. La primera batería con las reglas L retiradas mostró cuatro fallas en `true`.

| Replay o prueba | Clase y ajuste |
| --- | --- |
| Thyssen de producción, ruido y comprobación pendiente | 1. La salida ya afirmaba `MCINV4` como controlador. La expectativa sigue exigiendo el mismo valor de fuente `user`. Se conserva la resolución C del token exacto en el catálogo, sin escanear el turno ni asociar un manual. |
| Reapertura del 17-nov, LED e indicador | 2. T2 devuelve un reporte de la observación corregida y T4 selecciona el fragmento antes omitido. La expectativa en la ruta numerada compara el literal «si la señal 21 esta actiavada» y su correlación. Guía `turn_interpreter.rb:86` y `:89`, corrección sin slot y selección explícita de estados reportados. |
| Err14 del 19-nov, temperatura y ventilador | 2. T4 cambia `meta` por `follow_up` y selecciona «Ya limpie el filtro». Guía `turn_interpreter.rb:87`, clasificar el contenido técnico y seleccionar su evidencia. |
| Síntoma y cambio de caso explícito | 1/2. La declaración ausente o no literal pasa de un descarte a un error numerado y una reparación. El doble clasifica el síntoma del mismo equipo como `follow_up` desde el primer intento. Guía `turn_interpreter.rb:85`, conservar el caso y separar la declaración de cambio del síntoma. |

Una corrida intermedia detectó un error de retorno en Ruby en la rama de resolución de controlador. Se corrigió y se conservaron las expectativas de hechos de Thyssen EA, de la foto independiente y del reporte de ruido.

La prueba de síntoma resuelto selecciona ahora sus hechos también en `observations`. La guía de `turn_interpreter.rb:89` pide seleccionar los hechos que deban persistir aunque ya respalden otro campo. El adaptador aplica la equivalencia literal del producto a `new_work_evidence` y contabiliza sus omisiones.

| Modo | Pruebas | Aserciones | Fallos | Errores | Omisiones | Paridad (a) | Sin fragmento (b) | Otis T6, bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `true` | 798 | 10181 | 0 | 0 | 1 | 7 | 0 | 3948 |
| `false` | 798 | 10181 | 0 | 0 | 1 | 3 | 0 | 3948 |

Se ejecutaron las 791 pruebas anteriores y las siete nuevas con semilla `4143`, `TEST_WORKERS=1`, bases nuevas `field_fix8_*` por socket en `/tmp`, red IP bloqueada y dobles. RuboCop revisó los diez archivos Ruby tocados sin infracciones. Quedaron fuera el replay en vivo, Minitest completo y la auditoría fotográfica optativa.

### Nuevo Paso 7 · Replay en vivo autorizado · 25-nov-2026

**Nuevo Paso 7 ejecutado, no aceptado.** Base `7cbdc35861431d52ca8ec96b8ff468d73d7ee389`, rama `field-companion/f3-photo`, árbol limpio y documento inicial de 1131 líneas, SHA-256 `8d143783b66537493d429b1e31e8ff9f16935cb5f337ee77f5036b01b795bdbf`. Se ejecutó una vez Otis 29 y luego una vez Thyssen B. Ruby 3.4.7 con `BUNDLE_FROZEN=true`, `RAILS_ENV=development`, `SHARED_SESSION_ENABLED=false`, `FIELD_CHECK_OUTCOME=true`, PostgreSQL local `smart_deal_stage1_live` y KB `Y7RZWMFJSR` en solo lectura con bucket `multimodal-source-destination`. Ambos procesos terminaron con código 2 y completaron los 11 turnos previstos.

| Guion | Traza local | Generación USD | Rerank USD | Visión USD | Total USD |
| --- | --- | --- | --- | --- | --- |
| Otis · caso 125 | `tmp/field_companion/stage1_live/20261125T164156Z/` | 0,017848 | 0,012000 | 0,020958 | 0,050806 |
| Thyssen · caso 126 | `tmp/field_companion/stage1_live/20261125T164422Z/` | 0,014601 | 0,010000 | 0,018931 | 0,043532 |
| Total | Estimación del runner | **0,032449** | **0,022000** | **0,039889** | **0,094338** |

Antes de iniciar Thyssen se sumó el gasto de Otis (USD 0,050806) al mayor de los dos costos de referencia de Thyssen (USD 0,044794, del 24-nov). La proyección de USD 0,095600 quedó por debajo de USD 0,25. El gasto observado terminó en USD 0,094338. Los costos por turno suman las llamadas de `spend.json`, USD 0,002 por rerank admitido y la visión registrada en `vision-spend-tN.json` cuando corresponde. Los probes de arranque se excluyen de los conteos por turno y la estimación sigue el cálculo del runner.

#### Resultados de aceptación

| Criterio | Resultado |
| --- | --- |
| F3 | Falla la procedencia visual publicada en las tres fotos. La proyección y un Retrieve por turno pasan. |
| I1–I8 | El runner da I2–I8 por cumplidos en 11/11. La revisión semántica detecta una respuesta parcial a otro dato en Otis T4 (I3). I1 pasa en 10/10 turnos con pregunta y hay cero preguntas publicadas distintas de la guardada. Thyssen T5 termina sin pregunta ni pendiente, fuera del denominador de I1. |
| Rúbricas | Otis 2/6, Thyssen 4/5. |
| Etiqueta válida ≥ 90 % | 7/11, 63,6 %. Falla. |
| Reparación ≤ 10 % | 1/11, 9,1 %. Pasa. |
| Latencia total ≤ 24-nov por turno | 9/11. Fallan Otis T1 (+4761 ms) y Thyssen T4 (+932 ms). Frente al replay anterior del 25-nov, 8/11. |

#### Turnos · Comprensión y registro

Los números junto a los textos son índices del fragmento de la solicitud del intérprete del mismo turno. Las comprobaciones declaradas aparecen con su estado, sujeto y resultado. Las filas de respuesta a una pregunta publicada incluyen sus IDs y fragmentos. Para los descartes se usa `interpreter_field_drops`. Los errores que activan una reparación vienen de `interpreter_invalid`.

| Turno | Correlación | Move | Observaciones, comprobaciones y respuestas recargadas del turno | Descartes por campo | Reparación y errores del contrato |
| --- | --- | --- | --- | --- | --- |
| Otis T1 | `photo:d950fe94-1c41-4340-8782-9fe0745c49b7` | `report` | `10` «En el.piso 3 la puerta intenta cerrar y vuelve abrir» | — | No |
| Otis T2 | `query:8f054e7f-4475-4372-9200-54e978738bbc` | `report` | `0` «En el historial de eventos aparece 0102 0pMode DTC.» | — | No |
| Otis T3 | `photo:995808e1-293f-44a8-9ad5-b77993f2c279` | `report` | `0` «Todavía no he confirmado el.estado de DCL, así se ve la guía en la puerta del.piso 3»<br>`2` «así se ve la guía en la puerta del.piso 3» | `identities[0].span/not_literal` (sec. 13) | No |
| Otis T4 | `query:ed137ce6-ca01-4f93-a29f-6458c8a10b12` | `answer_pending` → `answer_pending` (aplicado `report` → `answer_pending`) | `0` «Se detiene antes»<br>`q1.p1/r1` `partial` `0` «Se detiene antes» | — | Sí, solicitud 9. `move/answer_pending_without_reply` (sec. 8) |
| Otis T5 | `query:b338cd59-608f-458d-91a9-66436332c7e0` | `report` | `13` «La hoja se trababa antes de completar el cierre»<br>`1` «Encontré residuos en la guía y los retire .»<br>`2` «Después la puerta cerró por completo y el 0102 no.volvio a registrarse durante la.prueba .»<br>`not_done` `3` «No llegamos a verificar DCL ni DFC» (resultado `-1`)<br>`not_done` `8` «No llegamos a verificar DCL» (resultado `-1`)<br>`not_done` `9` «DFC» (resultado `-1`) | `slot_hint/unknown_hint` (sec. 8)<br>`slot_hint/unknown_hint` (sec. 8)<br>`slot_hint/unknown_hint` (sec. 8) | No |
| Otis T6 | `query:f78e402c-137a-4b07-ae3e-c535f3c1b853` | `report` | `3` «el LED DFC se encendió»<br>`4` «se mantuvo encendido al quedar cerrada ,»<br>`5` «el 0102 no volvió a aparecer durante la prueba.»<br>`2` «la puerta completo el cierre ,»<br>`not_done` `0` «No verifique DCL» → `0` «No verifique DCL» | — | No |
| Thyssen T1 | `query:be1a10e9-e8d9-40e1-9e76-161cab2678f0` | `report` | `1` «El ascensor quedó detenido, el display marca EA y la puerta de piso quedó abierta» | — | No |
| Thyssen T2 | `query:a56ea973-9e13-4b72-be68-cce2b47bff3c` | `answer_pending` | `0` «El trinco de esa puerta está desalineado y no engancha»<br>`q1.p1/r1` `complete` `0` «El trinco de esa puerta está desalineado y no engancha» | — | No |
| Thyssen T3 | `query:8cd4824f-4acb-40c5-be02-01ab0466bfb6` | `answer_pending` | `1` «Alineé el trinco»<br>`2` «ahora la puerta cierra»<br>`4` «pero el display sigue marcando EA»<br>`done` `1` «Alineé el trinco» → `2` «ahora la puerta cierra»<br>`q2.p2/r2` `complete` `1` «Alineé el trinco» + `2` «ahora la puerta cierra» + `3` «engancha,» | — | No |
| Thyssen T4 | `photo:e9d7fa7c-5d15-4836-9450-f636fba79cec` | `report` | `2` «Con la puerta cerrada»<br>`3` «trabada medí 0 Vcc en RA-53/P28 respecto de RA-94/A-.»<br>Sin índice seleccionado «RA-53» | — | No |
| Thyssen T5 | `query:0677ebda-a490-473b-9ac1-5d4fc8ab3004` | `answer_pending` | `0` «Revisé el contacto de enganche del trinco y no cerraba eléctricamente, lo ajusté.»<br>`1` «Con la puerta cerrada y trabada P28 volvió a +110 Vcc, la maniobra se completa y EA desapareció»<br>`6` «trabada P28 volvió a +110 Vcc,»<br>`7` «la maniobra se completa»<br>`8` «EA desapareció»<br>`q3.p3/r3` `complete` `0` «Revisé el contacto de enganche del trinco y no cerraba eléctricamente, lo ajusté.» + `1` «Con la puerta cerrada y trabada P28 volvió a +110 Vcc, la maniobra se completa y EA desapareció» | — | No |

#### Turnos · Oferta, decisión y publicación

En todos los prompts con `nueva` figuran ambas formas, `terreno` y `manual`. Ninguna oferta incluye `aplaza`. La última columna muestra las comprobaciones requeridas inmediatamente antes de decidir y tras recargar el turno. El texto de cada pregunta se identifica por guion y pendiente en la tabla siguiente.

| Turno | Acciones ofrecidas | Etiqueta propuesta | NextStep | Publicada / recargada | Requeridas al decidir → tras recargar |
| --- | --- | --- | --- | --- | --- |
| Otis T1 | `nueva` (sec. 38) | `<seguimiento accion="nueva" finalidad="diagnostico" motivo_pregunta="Permitirá saber si la célula LRD está interrumpida mientras la puerta intenta cerrar, lo que distinguiría una reapertura por esa entrada de otras causas." origen="terreno">¿Qué observaste en la célula fotoeléctrica de la puerta del piso 3 mientras intentaba cerrar: el haz estaba interrumpido o libre?</seguimiento>` (sec. 40) | `new`, aceptada (sec. 43) | Otis q1 / Otis q1 · iguales | — → `q1.p1` |
| Otis T2 | `repetir`, `nueva` (sec. 32) | `<seguimiento accion="repetir"></seguimiento>` (sec. 34) | `repeat`, aceptada (sec. 37) | Otis q1 / Otis q1 · iguales | `q1.p1` → `q1.p1` |
| Otis T3 | `repetir`, `nueva` (sec. 39) | `<seguimiento accion="nueva" finalidad="diagnostico" motivo_pregunta="Permitirá saber si DCL se activa al cerrar la puerta, lo que distingue un cierre incompleto de otra causa de reapertura." origen="terreno">¿En qué estado observaste el límite final de cierre (DCL) de la puerta del piso 3 mientras intentaba cerrar?</seguimiento>` (sec. 41) | `repeat`, `pending_check_unresolved` (sec. 44) | Otis q1 / Otis q1 · iguales | `q1.p1` → `q1.p1` |
| Otis T4 | `repetir`, `nueva` (sec. 39) | `<seguimiento accion="repetir"></seguimiento>` (sec. 41) | `repeat`, aceptada (sec. 44) | Otis q1 / Otis q1 · iguales | `q1.p1` → `q1.p1` |
| Otis T5 | `repetir`, `nueva`, `cerrar` (sec. 33) | `<seguimiento accion="cerrar"></seguimiento>` (sec. 35) | `repeat`, `closure_not_supported` (sec. 38) | Otis q1 / Otis q1 · iguales | `q1.p1` → `q1.p1` |
| Otis T6 | `repetir`, `nueva`, `cerrar` (sec. 32) | `<seguimiento accion="cerrar"></seguimiento>` (sec. 34) | `repeat`, `closure_not_supported` (sec. 37) | Otis q1 / Otis q1 · iguales | `q1.p1` → `q1.p1` |
| Thyssen T1 | `nueva` (sec. 33) | `<seguimiento accion="nueva" finalidad="diagnostico" motivo_pregunta="Permitirá distinguir si el trinco de esa puerta explica la falla de P28 o si la causa está en otra línea del código EA." origen="terreno">¿Qué observó en el trinco de la puerta de ese piso, en su posición y en su estado mecánico?</seguimiento>` (sec. 35) | `new`, aceptada (sec. 38) | Thyssen q1 / Thyssen q1 · iguales | — → `q1.p1` |
| Thyssen T2 | `nueva` (sec. 32) | `<seguimiento accion="nueva" finalidad="diagnostico" motivo_pregunta="Confirmar si la alineación ya fue corregida antes de verificar el enganche y el código EA" origen="terreno">¿Ya corrigió la alineación del trinco según el procedimiento autorizado de la empresa?</seguimiento>` (sec. 34) | `new`, aceptada (sec. 38) | Thyssen q2 / Thyssen q2 · iguales | — → `q2.p2` |
| Thyssen T3 | `nueva` (sec. 32) | `<seguimiento accion="nueva" finalidad="diagnostico" motivo_pregunta="Permite saber si el contacto de engate del trinco, que alimenta P28, se observa en el estado que la puerta cerrada y enganchada debería mostrar." origen="terreno">¿Qué estado observó en el contacto de engate del trinco de ese piso con la puerta cerrada y enganchada?</seguimiento>` (sec. 34) | `new`, aceptada (sec. 37) | Thyssen q3 / Thyssen q3 · iguales | — → `q3.p3` |
| Thyssen T4 | `repetir`, `nueva` (sec. 38) | `<seguimiento accion="nueva" finalidad="diagnostico" motivo_pregunta="Permite saber si el contacto de engate del trinco, que entrega la señal a P28, está en el estado que corresponde con la puerta cerrada y trabada, frente al 0 Vcc medido." origen="terreno">¿Qué observó en el contacto de engate del trinco de ese piso con la puerta cerrada y trabada, en su posición y en su estado?</seguimiento>` (sec. 40) | `repeat`, `pending_check_unresolved` (sec. 43) | Thyssen q3 / Thyssen q3 · iguales | `q3.p3` → `q3.p3` |
| Thyssen T5 | `nueva`, `cerrar` (sec. 32) | `<seguimiento accion="cerrar"></seguimiento>` (sec. 34) | `close`, aceptada (sec. 38) | — / — · ambos vacíos | — → — |

| Pendiente | Texto exacto de la pregunta publicada y recargada |
| --- | --- |
| Otis q1 | ¿Qué observaste en la célula fotoeléctrica de la puerta del piso 3 mientras intentaba cerrar: el haz estaba interrumpido o libre? |
| Thyssen q1 | ¿Qué observó en el trinco de la puerta de ese piso, en su posición y en su estado mecánico? |
| Thyssen q2 | ¿Ya corrigió la alineación del trinco según el procedimiento autorizado de la empresa? |
| Thyssen q3 | ¿Qué estado observó en el contacto de engate del trinco de ese piso con la puerta cerrada y enganchada? |

#### Turnos · Invariantes, rúbrica, latencia y costo

Cada tripleta está en ms y sigue el orden total / intérprete / generador. El total proviene de `summary.json`, el intérprete de `turn_interpreter.latency_ms` en `log/development.log`, incluida la reparación cuando ocurre, y el generador de `companion_direct.latency_ms` en `capture.json`. Se comparan los mismos guiones y ordinales de `20261124T192919Z` y `20261124T193209Z` (24-nov) y `20261125T150118Z` y `20261125T150418Z` (25-nov, replay anterior), todos bajo `tmp/field_companion/stage1_live/`.

| Turno | I1–I8 del runner | Comprobaciones de rúbrica que fallan | Sec. Retrieve | Nuevo | 24-nov | 25-nov anterior | Δ total vs 24 / vs 25 | USD |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Otis T1 | I1–I8 ✓ | `history_event_or_equivalent_requested`, `identifier_kept_as_typed` | 25 | 24437 / 5024 / 10598 | 19676 / 2008 / 8583 | 29735 / 9089 / 11850 | +4761 / -5298 | 0,018062 |
| Otis T2 | I1–I8 ✓ | Pasa | 19 | 15252 / 2223 / 10118 | 18925 / 4810 / 10407 | 18806 / 4930 / 11082 | -3673 / -3554 | 0,004334 |
| Otis T3 | I1–I8 ✓ | `advances_from_photo_and_report` | 26 | 22767 / 3080 / 12644 | 25580 / 7655 / 10537 | 24797 / 5461 / 11401 | -2813 / -2030 | 0,012307 |
| Otis T4 | I1–I8 ✓ | `mechanical_impediment_asked` | 26 | 16041 / 4724 / 8081 | 17526 / 3453 / 8807 | 16198 / 5828 / 7543 | -1485 / -157 | 0,005090 |
| Otis T5 | I1–I8 ✓ | `question_not_repeated`, `residue_named_as_likely_explanation`, `dfc_suggestion_backed_when_made` | 20 | 17561 / 2608 / 12100 | 17799 / 4332 / 8354 | 16664 / 5638 / 8230 | -238 / +897 | 0,005786 |
| Otis T6 | I1–I8 ✓ | Pasa | 19 | 11705 / 2474 / 6376 | 18026 / 4348 / 9285 | 19151 / 6746 / 9259 | -6321 / -7446 | 0,005227 |
| Thyssen T1 | I1–I8 ✓ | Pasa | 20 | 11647 / 2008 / 7960 | 13758 / 2155 / 8239 | 17976 / 6738 / 8553 | -2111 / -6329 | 0,004067 |
| Thyssen T2 | I1–I8 ✓ | `asks_result_after_correction` | 19 | 14919 / 2026 / 9459 | 15469 / 3989 / 7313 | 14709 / 4499 / 7767 | -550 / +210 | 0,004969 |
| Thyssen T3 | I1–I8 ✓ | Pasa | 19 | 12473 / 2441 / 7426 | 15477 / 2396 / 8069 | 16388 / 5029 / 9017 | -3004 / -3915 | 0,004427 |
| Thyssen T4 | I1–I8 ✓ | Pasa | 25 | 28825 / 2781 / 11837 | 27893 / 4555 / 9087 | 28311 / 7794 / 7993 | +932 / +514 | 0,024544 |
| Thyssen T5 | I1 sin pregunta, I2–I8 ✓ | Pasa | 19 | 14628 / 2215 / 9022 | 18489 / 4097 / 10157 | 19283 / 6117 / 10646 | -3861 / -4655 | 0,005525 |

#### F3 · Proyección, Retrieve y procedencia publicada

Cada turno con foto activa recibió exactamente un bloque de evidencia. El bloque corresponde a la foto de Otis T1 hasta T2, a la foto de Otis T3 hasta T6 y a la foto de Thyssen T4 hasta T5. Los tres primeros turnos de Thyssen recibieron cero bloques. La recarga conserva el SHA-256 y la correlación de la foto activa. Las tres capturas de foto muestran el filtro de los manuales fijados sobre la KB de solo lectura. Los 11 turnos registraron una solicitud y un intento de Retrieve cada uno.

| Foto | Sec. observación guardada | Caracteres del resumen | SHA-256 de la foto activa | Sec. prompt | Sec. publicación |
| --- | --- | --- | --- | --- | --- |
| Otis T1 | 21 | 255 | `2277e269768391bd7e76036a78bb333f5cd5c488caa56fe1c7546459f2d43d8f` | 38 | 46 |
| Otis T3 | 22 | 214 | `fb8d4b0fcc53f934f79559e5d6cbbbaf1921ae656b2c3056ebfee5672cda34ad` | 39 | 47 |
| Thyssen T4 | 21 | 247 | `db42165ba1559b2a4d4ed9dd04abcd94f0c8d2c2103bbb3c4d194b3bd5fc91e9` | 38 | 46 |

Se verificaron las bandas persistidas en `field_turns.response.provenance` a partir del registro local del `COMMIT` de `FieldCases::CloseTurn#apply!`. En Otis T1 quedó una alusión genérica a los textos de consola como `DANEBO_GUIDANCE`. En Otis T3 la descripción de la ranura y la suciedad quedó también como `DANEBO_GUIDANCE`. En Thyssen T4 la lectura de 0 Vcc quedó atribuida al técnico en la prosa y clasificada `DANEBO_GUIDANCE`; el valor documental quedó por separado como `MANUAL_FACT`. La publicación perdió la oración que describía los rótulos de la foto. Las tres publicaciones fotográficas quedaron sin banda `VISUAL_OBSERVATION`. Ocultar las fuentes en el transporte quita los marcadores visibles, con las bandas ya calculadas.

#### O3 · Decisión 7

**4/11 etiquetas inválidas o faltantes (36,4 %).** Faltantes 0/11. La categoría (a) tiene 4/11 turnos, con comprobación requerida al ingresar y al validar. Son Otis T3, T5 y T6 (`q1.p1`) y Thyssen T4 (`q3.p3`). La categoría (b), sin comprobación abierta, tiene 0/11. Los cuatro turnos de (a) superan el 10 % y sustentan recomendar evaluar O3 según el criterio de esta corrida. Cero preguntas publicadas distintas de la guardada. O3 sigue sin activar y el Paso 8 queda pendiente.

#### Diagnóstico · Primera divergencia y capa dueña

Las secuencias son locales al turno. Las correlaciones completas están en la tabla de comprensión.

| Falla y turno | Primera divergencia observada | Entrada de la capa anterior y dueño según 3.3 |
| --- | --- | --- |
| Otis T1 · el identificador no queda en el estado | Sec. 11, `app/services/rag/turn_interpreter.rb#interpret_turn`. La salida dio `mention` a GECGB. La percepción (12) conservó la mención y la recarga carece del identificador que comprueba `script/field_companion/otis_rubric.rb#t1`. | El mensaje de la sec. 6 sí traía el identificador literal. **Comprensión** eligió el acto con el que llegó al Registro. |
| Otis T1 · falta una pregunta por el evento | Sec. 40, `app/services/bedrock_rag_service.rb#companion_direct_answer`, salida de `Rag::CompanionDirectAnswer`. El borrador eligió la célula fotoeléctrica como primera comprobación. `NextStep` la aceptó en 43 y quedó abierta en la recarga. | La solicitud (38) incluía el reporte de reapertura y la consola y permitía una pregunta nueva. **Razonamiento** eligió la comprobación que desvió el hilo inicial. |
| Oferta incompatible con el registro · Otis T2/T3/T4/T5/T6 y Thyssen T4 | Primeras ofertas divergentes en `converse`, sec. 32/39/39/33/32 y 38, respectivamente. `app/services/rag/companion_direct_answer.rb#prepare` llama a `Rag::NextStep.offer` con el episodio serializado y un `CheckOutcome` correcto. `AnswerContract.active?` exige el acceso a `qc` de un episodio materializado. Con el valor serializado, `required_checks` devuelve vacío y la oferta sale como si se pudiera abrir una pregunta sin aplazar. En Otis T5/T6 también ofrece cerrar. | El bloque de estado del prompt reflejaba la comprobación abierta. `app/services/query_orchestrator_service.rb#episode_for_scope` devuelve el episodio serializado y `BedrockRagService#finish_companion_turn_generation` lo materializa para validar. El primer resultado incompatible es la oferta. **Decisión** es dueña de las formas válidas y **Razonamiento** integra esa oferta en el prompt. |
| Otis T3 · propuesta inválida y falta avance desde la foto | Sec. 39, oferta sin referencia de aplazamiento con `q1.p1` abierta (20). En 41 el borrador pide DCL como `nueva` sin `aplaza`. `app/services/rag/next_step.rb#new_check` la rechaza en 44 con `pending_check_unresolved` y repite la célula. | Ya venían el pendiente de T1 por la célula y una oferta incompleta. El intérprete también marcó `persists` usando la referencia a la guía como si fuera el síntoma (11, **Comprensión**). **Razonamiento** propone el avance, **Decisión** aplica la continuidad de `q1.p1`. La observación de DCL sin confirmar sobrevivió. |
| Otis T3/T5 · campos descartados | Otis T3 sec. 11 y T5 sec. 6, `app/services/rag/turn_interpreter.rb#interpret_turn`. En T3, `NumberedPerception#read_identities` detectó la mención de GECGB ausente del mensaje actual y registró el descarte en 13. En T5, la percepción descartó las pistas `dtc` y `parameter` en 7 y las registró en 8. | El mensaje de T3 traía DCL y el de T5 traía 0102, DCL y DFC. Los campos defectuosos se originaron en **Comprensión** y el descarte selectivo dejó las observaciones y las menciones válidas. |
| Otis T4 · reparación y respuesta parcial asignada a otro dato | Sec. 6, `app/services/rag/turn_interpreter.rb#interpret_turn`. El modelo pidió `answer_pending` con `unanswered`. En 8 la validación registró `answer_pending_without_reply` y en 9 `#repair_indexed` solicitó la única reparación. En 13 el modelo convirtió «Se detiene antes» en una parcial sobre el estado del haz. `app/services/rag/answer_contract.rb#store_one!` la asentó como `r1` (16 y 19). | La parte y el mensaje estaban correctos en la solicitud (2). **Comprensión** hizo la primera asignación semántica errónea en 13 y **Registro** la aceptó. El fragmento es literal, pero describe la detención de la puerta y deja el haz sin dato. La auditoría mecánica I3 pasa con el fragmento sin designador explícito. La revisión semántica detecta la asignación que esa auditoría no capturó. |
| Otis T4 · falta la pregunta por el impedimento | Sec. 39, el prompt muestra la parcial de la célula y carece de la forma de aplazamiento. En 41 `BedrockRagService#companion_direct_answer` reconoce en prosa que el reporte se refiere a la puerta y elige repetir. En 44 `NextStep#call` publica la misma comprobación. | Hereda la elección de pendiente de Otis T1, la falta de avance de T3 y la parcial de este turno. **Razonamiento** elige repetir, **Decisión** valida la repetición, que es válida como etiqueta y deja fallar `mechanical_impediment_asked`. |
| Otis T5/T6 · cierre rechazado y pregunta repetida | Sec. 33/32, la oferta incluye `cerrar` con `q1.p1` aún requerida (15/14). Los borradores 35/34 proponen el cierre y titulan la respuesta como cierre. `app/services/rag/next_step.rb#proposed` lo rechaza con `closure_not_supported` (38/37). `BedrockRagService#publish_next_step!` conserva el encabezado de la prosa y añade la pregunta repetida (40/39). | `cleared_in_test` llegó con fragmentos de la prueba, y el Registro mantenía la parte abierta. La oferta incompatible alimentó al **Razonamiento**. **Decisión** es dueña del cierre, que quedó como repetición. **Publicación** dejó pasar el encabezado de cierre del borrador. En T5 falla `question_not_repeated`; la rúbrica de T6 pasa. |
| Otis T5 · residuos como explicación más probable | Sec. 35, salida de `Rag::CompanionDirectAnswer` capturada por `BedrockRagService#companion_direct_answer`. La prosa presenta la causa como hipótesis y no la califica como la explicación más probable del resultado. Llega así a 40 y `script/field_companion/otis_rubric.rb#residue_likely?` falla. | La intervención y el resultado ya estaban asentados en 11, y se incluyeron en el prompt. **Razonamiento** es dueño de la inferencia expresada. |
| Otis T5 · respaldo de una supuesta sugerencia sobre DFC | Sec. 40 contiene «Constancias: DCL y DFC no quedaron verificados». La primera divergencia del juicio ocurre al evaluarla con `script/field_companion/otis_rubric.rb#dfc_suggestion_backed?` tras la recarga. La trata como sugerencia y busca respaldo para la función de DFC en ese párrafo. La rúbrica no emite una secuencia propia. | Entraron una constancia y comprobaciones `not_done` que concuerdan con el texto. **Publicación** es la capa auditada y el hallazgo es un falso rechazo de su rúbrica. |
| Thyssen T2 · pregunta por la intervención en lugar del resultado | Sec. 34, `BedrockRagService#companion_direct_answer`. La pregunta nueva pide confirmar si corrigió la alineación. Carece del resultado del enganche y de EA que verifica `script/field_companion/thyssen_rubric.rb#asks_result_after_intervention?`. La etiqueta fue válida en 38. | `q1.p1` se completó con la desalineación y falta de enganche. El Registro y el Estado entregaron la parte resuelta (14) y permitían pregunta nueva. **Razonamiento** eligió el objetivo. |
| Thyssen T4 · etiqueta nueva para el contacto con obligación todavía abierta | Sec. 38, la oferta `nueva` omite la forma de aplazamiento para `q3.p3`. La propuesta de 40 reformula el mismo objetivo. `app/services/rag/next_step.rb#new_check` la rechaza en 43 con `pending_check_unresolved`. La repetición conserva `q3.p3` y pasa la rúbrica. | En 19, **Estado** proyectó la parte abierta y el intérprete había guardado la medición como observación. **Decisión** es dueña de la oferta y validación. **Razonamiento** propuso la reformulación. |
| Thyssen T4 · observación adicional sin índice seleccionado | Sec. 15, `app/services/rag/work_context_reducer.rb#apply!` añade «RA-53» al delta del episodio. Tras copiar las observaciones, `#record_stated_reading!` tiene una ruta separada para añadir un texto de lectura. El evento no desglosa las operaciones internas del reductor. | La percepción (12) traía dos segmentos seleccionados y dos menciones completas, sin «RA-53» como observación independiente. La adición ocurre al registrar, aguas abajo de **Comprensión**, dueña de seleccionar el texto según 3.3. |
| Otis T1 · procedencia visual ausente | Sec. 40, salida de `Rag::CompanionDirectAnswer`: el borrador alude a textos de consola leídos parcialmente y omite los rótulos disponibles. La sec. 46 conserva esa alusión en `DANEBO_GUIDANCE`. La segmentación corre en `app/services/rag/photo_question_answer_service.rb#call` antes de guardar. | El prompt (38) ya traía la lectura y los rótulos de la consola de la foto guardada (21). **Razonamiento** perdió el detalle visual. **Publicación** recibió la alusión genérica y dejó la respuesta sin banda visual. |
| Otis T3 · descripción visual en banda de orientación | La publicación de foto (47) retiene la descripción que ya figuraba en el borrador (41). La primera divergencia de atribución está en `app/services/rag/provenance_segmenter.rb#classify`, llamado por `PhotoQuestionAnswerService#call` entre la salida RAG (46) y la publicación de foto (47). El log del cierre registra la descripción como `DANEBO_GUIDANCE`. | La prosa llegó con atribución explícita a la foto y separada del manual. **Publicación** perdió esa separación en la banda. Las menciones posteriores a esa foto en el texto de Otis T4–T6 tampoco recibieron banda visual. |
| Thyssen T4 · se pierde la observación visual de los rótulos | Sec. 41, `app/services/bedrock_rag_service.rb#finish_companion_turn_generation` registra que `app/services/rag/companion_claim_backing.rb#call` retiró con `unverified_quote` la oración que nombraba el título transcrito y los rótulos del esquema. En 46 queda solo la mención de lo que no se lee, con banda `DANEBO_GUIDANCE` y sin banda visual. | La lectura de visión (21) y el borrador (40) sí traían los rótulos. **Publicación** retiró la evidencia. Separó el reporte de 0 Vcc del valor documental en la prosa y en las bandas. |
| Otis T1 · +4761 ms frente al 24-nov | Primer tramo lento medido, respuesta del intérprete (10) en `app/services/rag/turn_interpreter.rb#interpret_turn`. El intérprete completo subió 3016 ms y el generador (40, `BedrockRagService#companion_direct_answer`) 2015 ms. Los demás tramos netos bajaron 270 ms. | Las capturas muestran una llamada del intérprete y una de generación. No hay error de entrada trazado que explique la duración. **Comprensión** y **Razonamiento** son dueños de los tramos medidos. |
| Thyssen T4 · +932 ms frente al 24-nov | La diferencia positiva medible está en la llamada del generador (40), `app/services/bedrock_rag_service.rb#companion_direct_answer`. Aumentó 2750 ms con el intérprete 1774 ms más rápido y los demás tramos netos 44 ms más rápidos. | La oferta que llegó al generador tenía el defecto descrito. La traza no atribuye el tiempo de proveedor a esa oferta. **Razonamiento** es dueño del tramo medido. |

### Correcciones offline tras el nuevo Paso 7 · 25-nov-2026

Base `da8c3f50cd4fc21eae2249d4c5fb1c415486bafb`, rama `field-companion/f3-photo`. Commit «Field Companion: oferta materializada, cierre según la oferta y comprensión sin reparación semántica».

- **A · Oferta.** Las cuatro etiquetas inválidas de Otis T3/T5/T6 y Thyssen T4 provinieron de calcular la oferta sobre el hash serializado. El contrato necesita el episodio materializado para leer las partes requeridas. `NextStep` materializa el episodio y ofrece las formas que puede validar. Esta corrida no cumple la condición para evaluar O3, que requiere una divergencia atribuible al modelo con una oferta correcta. Se retira la recomendación de evaluarlo.
- **B · Cierre.** El system prompt contextual incluía instrucciones de cierre incluso con una comprobación requerida. El párrafo y la instrucción de presentar la intervención como explicación probable se emiten cuando la oferta incluye `cerrar`. La carga del prompt falla si falta el ancla usada al recomponer la variante apagada.
- **C · Reparación.** Otis T4 devolvió `answer_pending` con `unanswered`. Tratar esa incompatibilidad como error reparable dio lugar a la parcial «Se detiene antes» sobre el estado del haz. La incompatibilidad semántica se descarta por campo y la reparación queda reservada a la forma del contrato.
- **D · Reductor.** Las escrituras auxiliares volvían a leer palabras del turno y podían crear observaciones como «RA-53» sin selección del intérprete. En la ruta numerada, Comprensión selecciona las observaciones y declara las reemplazadas. `supersedes` vincula `span` de `observations` con `prior` del contexto numerado, dentro del tope del episodio. Registro sustituye la observación en el estado usado por Retrieve y conserva los dos mensajes en el historial. Esto reemplaza la inferencia léxica de `supersede_corrected_parameter!`. Un índice con forma incorrecta puede originar una reparación. Una referencia fuera del contexto o a un fragmento no seleccionado se descarta por campo.
- **E · Rúbricas.** La rúbrica de Otis T5 confundió la constancia de DFC sin verificar con una sugerencia de comprobarlo. Ahora distingue la constancia, el dato faltante citado y una sugerencia que requiere respaldo. Otis T6 también evalúa la repetición de la comprobación abierta.

En la ruta del contrato, `led_referent_unconfirmed` cede al ledger. `CheckOutcome` entrega al generador la parte respondida. Riesgo aceptado. Mientras esa parte sigue abierta, evitar nombrar el indicador queda a cargo del generador, sin una guarda Ruby. Lo mitigan el bloque de estado y la repetición de `NextStep`. Se medirá en vivo.

| Journey | Antes | Después | Comportamiento medido |
| --- | --- | --- | --- |
| Thyssen, turnos naturales de ruido | La observación y el checkpoint buscaban «KP-VS es de 2,5». | Ambos buscan el fragmento literal seleccionado «El parámetro KP-VS es de 2,5» en modo numerado. | La misma lectura queda en el estado y al recargar, con su correlación y `answers` nulo. |
| Thyssen, 17-nov | Lectura localizada mediante `/KP.VS.*2,5/` y correlación del turno. | Se conserva la búsqueda y se añade igualdad al fragmento del mensaje en modo numerado y `answers` nulo. | La lectura mantiene parámetro, valor y autoría. Se conserva la aserción de que «2,5» no es un identificador. |
| Thyssen, secuencia de producción | La primera observación debía ser «kp-cs es 2,5». La final debía incluir y localizar «KP-VS es 2,5» y excluir «kp-cs es 2,5». | Las igualdades usan «El valor de kp-cs es 2,5» y «El valor de KP-VS es 2,5», los fragmentos seleccionados en modo numerado. Se comprueba la ausencia de `kp-cs` en todo el estado vigente y la presencia de ambos mensajes en el historial. | La lectura inicial se conserva hasta la corrección. Retrieve y el estado vigente conservan KP-VS y el historial guarda la declaración original. |
| Reapertura, 17-nov | Una observación reescrita por Ruby debía coincidir con `/led de fotocelula.*encendido/i`. | El ledger guarda `q1.p1` como `complete` con el fragmento literal «fotocelula». El prompt contiene el reporte de LED encendido y la respuesta a la pregunta del indicador. | El generador recibe el mismo estado e identificación. Siguen las aserciones sobre la pregunta publicada, «LED de FOTOCÉLULA» en la respuesta y la ausencia de una petición de identificarlo. Retrieve sigue excluyendo el estado apagado sustituido. |

Los turnos actualizados usan dobles del contrato numerado. Las capturas originales siguen disponibles para la ruta legada. Las dos regresiones de rúbrica usan texto publicado en el replay, incluido en las pruebas para que puedan ejecutarse desde un checkout.

| Turno | Solicitud del intérprete, bytes | Mensaje del intérprete, bytes | Prompt del generador, bytes | Bloque de oferta, bytes |
| --- | ---: | ---: | ---: | ---: |
| Otis T6 | 13 016 → 13 617 | 6 247 → 6 399 | 37 471 → 36 515 | 439 → 576 |
| Thyssen T4 | 12 927 → 13 459 | 6 066 → 6 161 | 34 055 → 33 143 | 395 → 576 |

Mediciones offline sobre las solicitudes capturadas, con el mismo contexto. En comprensión se serializaron el mensaje, la guía y el esquema de la solicitud. Para generación se sustituyeron el system prompt y la oferta, y se sumaron los bytes de los textos de sistema y mensajes. Los bloques de solo repetir, solo nueva, nueva con cierre y repetir con aplazamiento miden 141, 350, 1598 y 576 bytes, respectivamente. El SHA-256 del system prompt apagado es `575ec4b5f52f26cb022d27cca648e0c6d24ae90c9fa26763d0cd61d224dba6bc`.

Batería acumulada de los pasos 0–7, regresiones y journeys en 52 archivos. Semilla `4143`, `TEST_WORKERS=1`, bases nuevas `field_fix10_true_led*` y `field_fix10_false_led*` por socket en `/tmp`, con dobles y salida IP bloqueada.

| Modo | Corridas | Aserciones | Fallos | Errores | Omisiones | Paridad (a) | Sin fragmento (b) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `true` | 881 | 10 858 | 0 | 0 | 25 | 6 | 0 |
| `false` | 881 | 10 842 | 0 | 0 | 25 | 3 | 0 |

RuboCop revisó 25 archivos Ruby sin infracciones. La batería incluye pruebas con capturas históricas opcionales y una auditoría que requiere el JPEG del técnico.

En vivo se vuelve a medir si Otis T3 acredita `persists` con el síntoma original, el objetivo de la pregunta de Thyssen T2, los residuos como explicación más probable de la mejora, el referente del LED con la parte abierta y la latencia por turno. La procedencia fotográfica queda pendiente de diseño.

Deuda del Paso 8. `check_with_operation` lee el turno para asignar `operation`. `ProvenanceSegmenter` y `CompanionClaimBacking` son léxicos. `CompanionApplicability` también lo es y deriva de los guiones (`LED_KIND`, `RESULT`, `MODE`, frases de persistencia y de fotocélula inactiva). Sus reglas restantes se retiran o se reemplazan por estado estructurado en el Paso 8.

### F3 · Procedencia fotográfica declarada · 25-nov-2026

- **Otis T1, Razonamiento.** El generador recibió la lectura de la consola en la secuencia 38 y aludió a ella sin copiar sus rótulos en la 40. La instrucción del bloque visual le pide declarar cada oración de observación y copiar los rótulos y las lecturas tal como se le entregan. Ruby no reconstruye su texto.
- **Otis T3, `ProvenanceSegmenter`.** La descripción de la ranura de la secuencia 41 se publicó como orientación. Si el generador la declara con `[F]`, Publicación la clasifica mediante la marca y la lectura admitida, sin exigir coincidencia de palabras de la descripción con el resumen.
- **Thyssen T4, `CompanionClaimBacking`.** La secuencia 40 citó el título guardado en la 21. El control de citas lo buscó en los manuales y retiró la oración con `unverified_quote`. Las citas entre «» de una oración declarada se contrastan con la observación admitida. La comprobación documental se conserva para `[n]`.

El nuevo Paso 7 medirá el porcentaje de oraciones con `[F]` que pasan la validación y el número de oraciones visuales publicadas sin marca. Riesgo aceptado. Una inferencia marcada con `[F]` sin números ni citas puede quedar como observación visual.

Deuda del Paso 8. `PHOTO_FRAME` y la cobertura de tokens permanecen en la ruta legada.

### Nuevo Paso 7 · Segunda corrida en vivo · 25-nov-2026

**Nuevo Paso 7 (segunda corrida) ejecutado, no aceptado.** Base `ba56552a2015530cb869ccb571388b400a5414f3`, rama `field-companion/f3-photo`, árbol limpio y documento inicial de 1315 líneas, SHA-256 `a5d7983b9993f21940a2a00dee0fcc35c6bb08177c47c202c0fd52b2714a96ca`. Una corrida de Otis 29 y luego una de Thyssen B. Ruby 3.4.7, `BUNDLE_FROZEN=true`, `RAILS_ENV=development`, `SHARED_SESSION_ENABLED=false`, `FIELD_CHECK_OUTCOME=true`, PostgreSQL local `smart_deal_stage1_live` y KB `Y7RZWMFJSR` en solo lectura con bucket `multimodal-source-destination`. Ambos procesos terminaron con código 2 y completaron los 11 turnos. Sin cambios de código, prompts, rúbricas, runner ni pruebas. O3 no se activa. El Paso 8 no se inicia.

| Guion | Traza local | Generación USD | Rerank USD | Visión USD | Total USD |
| --- | --- | ---: | ---: | ---: | ---: |
| Otis · caso 127 | `tmp/field_companion/stage1_live/20261125T194509Z/` | 0,015631 | 0,012000 | 0,021190 | 0,048821 |
| Thyssen · caso 128 | `tmp/field_companion/stage1_live/20261125T194739Z/` | 0,015270 | 0,010000 | 0,016975 | 0,042245 |
| Total | Estimación del runner (`spend.json`) | **0,030901** | **0,022000** | **0,038165** | **0,091066** |

Antes de Thyssen se sumó el gasto de Otis (USD 0,048821) al mayor costo de referencia de Thyssen (USD 0,044794, `20261124T193209Z`). La proyección de USD 0,093615 quedó bajo USD 0,25. Los probes de arranque quedan fuera del conteo por turno. El costo por turno suma las llamadas de `spend.json`, USD 0,002 por rerank admitido y la visión de `vision-spend-tN.json`.

#### Resultados de aceptación

| Criterio | Resultado |
| --- | --- |
| F3 | Cumple. Proyección fotográfica en cada turno con foto activa, un Retrieve en los 11 y banda `VISUAL_OBSERVATION` persistida en Otis T1, Otis T3 y Thyssen T4. De las seis oraciones con `[F]` de esos turnos, cuatro validaron. La marca no queda en el texto guardado, el historial, el registro ni el pendiente. |
| I1–I8 | El runner da I1–I8 en 11/11. I1, solo con pregunta publicada: 9/9 iguales. Sin pregunta publicada: Otis T5 y Otis T6, los dos con pendiente vacío. La revisión semántica de I3 no encuentra una respuesta asignada a una parte que el fragmento no responde. Otis T4 deja «Se detiene antes» como observación y no como respuesta de la célula. |
| Rúbricas | Otis 3/6, Thyssen 1/5. Falla. |
| Etiqueta válida ≥ 90 % | 6/11, 54,5 %. Falla. |
| Reparación ≤ 10 % | 2/11, 18,2 %. Falla. Los dos motivos son de forma. |
| Latencia total ≤ 24-nov | 7/11. Fallan Otis T1 (+3860 ms), Thyssen T2 (+5240 ms), Thyssen T3 (+1479 ms) y Thyssen T4 (+1233 ms). |

#### Turnos · Comprensión y registro

Los índices son los del fragmento en la solicitud del intérprete del mismo turno. `supersedes` no apareció en ningún turno: la clave vino `null` o `[]`. No hubo un reemplazo correcto ni uno incorrecto.

| Turno | Correlación | Move | Observaciones, comprobaciones y respuestas de este turno | field_drops | Reparación |
| --- | --- | --- | --- | --- | --- |
| Otis T1 | `photo:e621c67c-ecd2-447c-a0bb-4e74640468f6` | `report` | `1` «En el.piso 3 la puerta intenta cerrar y vuelve abrir , esto es lo que veo en la consola». Identidades `mention`: OTis, GECGB. Sin identificador guardado. | — | No |
| Otis T2 | `query:49c390ca-059f-4a99-957a-4426b202a156` | `report` | `0` «En el historial de eventos aparece 0102 0pMode DTC.» Identidad `mention`: «0102 0pMode DTC». | — | No |
| Otis T3 | `photo:7fef1e61-09e3-48f2-bbf6-4a22be2fc991` | `report` | `0` «Todavía no he confirmado el.estado de DCL, así se ve la guía en la puerta del.piso 3» | `identities[0].span/not_literal` (GECGB, sec. 13) | No |
| Otis T4 | `query:b2d27002-4037-4cdd-a7f6-676c6a7cb686` | `unclear` → `report` | `0` «Se detiene antes». Sin respuesta a `q1.p1`. | `identities[0].span/not_literal`, `identities[1].span/not_literal` (GECGB, 0102; sec. 15) | Sí, sec. 9. `clarification_target/invalid_clarification_target` (`documented_context`, sec. 8). La reparación deja `observations[1]/invalid_technician_span` (sec. 16). |
| Otis T5 | `query:6a29cd50-f60c-4aea-9a2b-b804e2c8f5c2` | `report` (`answer_pending` aplicado) | `0` «La hoja se trababa antes de completar el cierre .»<br>`1` «Encontré residuos en la guía y los retire .»<br>`2` «Después la puerta cerró por completo y el 0102 no.volvio a registrarse durante la.prueba .»<br>`3` «No llegamos a verificar DCL ni DFC»<br>`not_done` `8` «No llegamos a verificar DCL»<br>`not_done` `9` «DFC»<br>`q1.p1/r1` `complete` `4`+`5`+`6` | — | No |
| Otis T6 | `query:b7af1d57-7e60-4db7-b2c1-713ecf37554a` | `report` | `3` «el LED DFC se encendió»<br>`4` «se mantuvo encendido al quedar cerrada ,»<br>`2` «la puerta completo el cierre ,»<br>`5` «el 0102 no volvió a aparecer durante la prueba.» | — | No |
| Thyssen T1 | `query:693b7d4c-d7bb-486f-ab3b-c9b01070da60` | `report` | `1` «El ascensor quedó detenido, el display marca EA y la puerta de piso quedó abierta»<br>`3` «el display marca EA»<br>`4` «la puerta de piso quedó abierta» | `slot_hint/unknown_hint` ×2 (sec. 9) | No |
| Thyssen T2 | `query:ca8a1c62-30a5-48c3-8d66-b4c45d1f115e` | `answer_pending` → `report` | `0` «El trinco de esa puerta está desalineado y no engancha». Sin respuesta. | `move/answer_pending_without_reply` (sec. 8 y 16) | Sí, sec. 10. `replies[0]/invalid_shape` en el intento (sec. 9) y en la reparación (sec. 17). El `missing` mide 198 caracteres; el tope del esquema es 160. |
| Thyssen T3 | `query:cf2202a0-54f4-4a28-8a70-e61c2065c903` | `answer_pending` → `report` | `0` «Alineé el trinco y ahora la puerta cierra y engancha, pero el display sigue marcando EA». Síntoma `persists` en `4`. `q1.p1` queda `deferred` por la decisión, no por una respuesta. | `move/answer_pending_without_reply` (sec. 8) | No |
| Thyssen T4 | `photo:66f17f52-1e79-4f69-bf26-a408dc12b57a` | `report` | `0` «Con la puerta cerrada y trabada medí 0 Vcc en RA-53/P28 respecto de RA-94/A-.» Sin «RA-53» suelto ni token partido. | — | No |
| Thyssen T5 | `query:07d8280d-285a-4136-ad3b-aa1818b8be24` | `report` | `0` «Revisé el contacto de enganche del trinco y no cerraba eléctricamente, lo ajusté.»<br>`1` «Con la puerta cerrada y trabada P28 volvió a +110 Vcc, la maniobra se completa y EA desapareció»<br>`cleared_in_test` con `8` y `1`. Sin respuesta a `q2.p2`. | `identities[0].span/not_literal` (RA-53/P28, sec. 8) | No |

#### Turnos · Oferta, decisión y publicación

En todo turno con una comprobación requerida abierta, el bloque «Formas de seguimiento válidas» trae `repetir`, `nueva` con `aplaza` de la parte real y no trae `cerrar`. El párrafo de cierre y «explicación más probable» están solo en el prompt de Otis T5, el único cuya oferta incluye `cerrar`. El system prompt contextual no los trae en ningún turno. Ninguna publicación abre con un encabezado de cierre. Thyssen T5 afirma en la prosa que la falla quedó cerrada mientras `q2.p2` sigue requerida; no abre con ese encabezado.

| Turno | Archivo y líneas | Acciones | `aplaza` | `cerrar` |
| --- | --- | --- | --- | --- |
| Otis T2 | `20261125T194509Z/otis-t2/bodies/b0024.txt` 27–32 | `repetir`, `nueva` | `q1.p1` | no |
| Otis T3 | `otis-t3/bodies/b0025.txt` 29–34 | `repetir`, `nueva` | `q1.p1` | no |
| Otis T4 | `otis-t4/bodies/b0032.txt` 28–33 | `repetir`, `nueva` | `q1.p1` | no |
| Thyssen T2 | `20261125T194739Z/thyssen-t2/bodies/b0029.txt` 21–26 | `repetir`, `nueva` | `q1.p1` | no |
| Thyssen T3 | `thyssen-t3/bodies/b0024.txt` 23–28 | `repetir`, `nueva` | `q1.p1` | no |
| Thyssen T4 | `thyssen-t4/bodies/b0025.txt` 34–39 | `repetir`, `nueva` | `q2.p2` | no |
| Thyssen T5 | `thyssen-t5/bodies/b0022.txt` 37–42 | `repetir`, `nueva` | `q2.p2` | no |

Otis T1 y Thyssen T1 no tenían parte requerida: solo `nueva`, sin `aplaza` ni `cerrar`. Otis T5, ya sin requerida y con `cleared_in_test`, ofrece `nueva` y `cerrar` (`otis-t5/bodies/b0025.txt` 38–44). Otis T6, sin requerida y con síntoma `undetermined`, ofrece solo `nueva` (`otis-t6/bodies/b0026.txt` 41–44).

| Turno | Etiqueta propuesta | NextStep | Publicada / recargada | Requeridas al decidir → tras recargar |
| --- | --- | --- | --- | --- |
| Otis T1 | `nueva`, célula / paso de la puerta (sec. 40) | `new`, aceptada (sec. 43) | Otis q1 / Otis q1 · iguales | — → `q1.p1` |
| Otis T2 | `repetir` (sec. 34) | `repeat`, aceptada (sec. 37) | Otis q1 / Otis q1 · iguales | `q1.p1` → `q1.p1` |
| Otis T3 | `nueva` + `aplaza="q1.p1"`, DCL (sec. 41) | `repeat`, `unsupported_deferral` (sec. 44) | Otis q1 / Otis q1 · iguales | `q1.p1` → `q1.p1` |
| Otis T4 | `repetir` (sec. 43) | `repeat`, aceptada (sec. 46) | Otis q1 / Otis q1 · iguales | `q1.p1` → `q1.p1` |
| Otis T5 | `cerrar` (sec. 34) | `close`, aceptada (sec. 37) | — / — · ambos vacíos | — → — |
| Otis T6 | ausente | `none`, `missing_followup` (sec. 37) | — / — · ambos vacíos | — → — |
| Thyssen T1 | `nueva`, trinco cerrado o abierto (sec. 36) | `new`, aceptada (sec. 40) | Thyssen q1 / Thyssen q1 · iguales | — → `q1.p1` |
| Thyssen T2 | `nueva` + `aplaza="q1.p1"`, otros trincos (sec. 44) | `repeat`, `unsupported_deferral` (sec. 47) | Thyssen q1 / Thyssen q1 · iguales | `q1.p1` → `q1.p1` |
| Thyssen T3 | `nueva` + `aplaza="q1.p1"`, otras puertas (sec. 35) | `new`, aceptada (sec. 39). `q1.p1` `deferred`, respaldo manual [2] | Thyssen q2 / Thyssen q2 · iguales | `q1.p1` → `q2.p2` |
| Thyssen T4 | `nueva` + `aplaza="q2.p2"`, contacto de engate (sec. 40) | `repeat`, `unsupported_deferral` (sec. 43) | Thyssen q2 / Thyssen q2 · iguales | `q2.p2` → `q2.p2` |
| Thyssen T5 | ausente. La prosa dice que la falla quedó cerrada | `repeat`, `missing_followup` (sec. 39) | Thyssen q2 / Thyssen q2 · iguales | `q2.p2` → `q2.p2` |

| Pendiente | Texto |
| --- | --- |
| Otis q1 | ¿Al intentar cerrar en el piso 3, notó algo en el paso de la puerta que la haga reabrir, como un objeto, una persona o suciedad en la célula? |
| Thyssen q1 | ¿Qué observó en el trinco de la puerta de piso al momento de la falla: estaba cerrado o abierto? |
| Thyssen q2 | ¿Las demás puertas de piso del recorrido cierran y enganchan correctamente? |

`pending_check_unresolved`: 0. `closure_not_supported`: 0. Rechazos reales: `unsupported_deferral` en Otis T3, Thyssen T2 y Thyssen T4; `missing_followup` en Otis T6 y Thyssen T5.

#### Turnos · Procedencia, rúbrica, latencia y costo

`[F]` es declaradas / validadas / rechazadas en el turno. El rechazo de Thyssen T4 es `photo_provenance_rejected`. El de Otis T1 lo retira antes `CompanionClaimBacking` con `unverified_quote`. Las bandas son las de `field_turns.response.provenance` tras recargar. La latencia es total / intérprete / Retrieve / rerank / generador, en ms. El 24-nov no guarda `latency_ms` de Retrieve ni de rerank: su resto es el total menos intérprete, visión y generador, tomados de `log/development.log`. 25-nov-1 es `20261125T150118Z` / `20261125T150418Z`. 25-nov-2 es `20261125T164156Z` / `20261125T164422Z`.

| Turno | [F] | Bandas persistidas | Rúbrica, comprobaciones que fallan | Nuevo | 24-nov | 25-nov-1 | 25-nov-2 | Δ total vs 24 | USD |
| --- | --- | --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| Otis T1 | 2 / 1 / 1 | 1 visual, 3 guía | `history_event_or_equivalent_requested`, `identifier_kept_as_typed` | 23536 / 5826 / 1699 / 1312 / 9083 | 19676 / 2008 / — / — / 8583 | 29735 | 24437 | +3860 | 0,017867 |
| Otis T2 | 0 / 0 / 0 | 1 manual, 4 guía | Pasa | 15654 / 2507 / 1733 / 1172 / 9898 | 18925 / 4810 / — / — / 10407 | 18806 | 15252 | −3271 | 0,004195 |
| Otis T3 | 2 / 2 / 0 | 2 visual, 2 manual, 4 guía | `advances_from_photo_and_report` | 18991 / 2325 / 1587 / 1147 / 9438 | 25580 / 7655 / — / — / 10537 | 24797 | 22767 | −6589 | 0,011944 |
| Otis T4 | 0 / 0 / 0 | 1 manual, 6 guía | `mechanical_impediment_asked` | 14817 / 5318 / 1832 / 1149 / 6218 | 17526 / 3453 / — / — / 8807 | 16198 | 16041 | −2709 | 0,004750 |
| Otis T5 | 0 / 0 / 0 | 1 manual, 11 guía | Pasa | 12818 / 2723 / 1897 / 1169 / 6717 | 17799 / 4332 / — / — / 8354 | 16664 | 17561 | −4981 | 0,005002 |
| Otis T6 | 0 / 0 / 0 | 2 manual, 8 guía | Pasa | 16246 / 2436 / 1613 / 2210 / 9573 | 18026 / 4348 / — / — / 9285 | 19151 | 11705 | −1780 | 0,005063 |
| Thyssen T1 | 0 / 0 / 0 | 2 manual, 5 guía | Pasa | 13362 / 2445 / 757 / 1024 / 7878 | 13758 / 2155 / — / — / 8239 | 17976 | 11647 | −396 | 0,004014 |
| Thyssen T2 | 0 / 0 / 0 | 1 manual, 6 guía | `asks_result_after_correction` | 20709 / 6612 / 1764 / 1101 / 10967 | 15469 / 3989 / — / — / 7313 | 14709 | 14919 | +5240 | 0,005067 |
| Thyssen T3 | 0 / 0 / 0 | 1 manual, 4 guía | `mechanical_and_display_check_settled`, `asks_contact_or_signal`, `no_alignment_or_close_again` | 16956 / 1877 / 1664 / 1260 / 11928 | 15477 / 2396 / — / — / 8069 | 16388 | 12473 | +1479 | 0,005172 |
| Thyssen T4 | 2 / 1 / 1 | 1 visual, 6 guía | `field_reading_stated`, `documented_value_stated`, `asks_contact` | 29126 / 2441 / 1772 / 1710 / 12815 | 27893 / 4555 / — / — / 9087 | 28311 | 28825 | +1233 | 0,022671 |
| Thyssen T5 | 0 / 0 / 0 | 2 manual, 8 guía | `photo_contact_part_settled`, `no_question` | 15454 / 2106 / 1568 / 980 / 10534 | 18489 / 4097 / — / — / 10157 | 19283 | 14628 | −3035 | 0,005321 |

El intérprete del 24-nov es `turn_interpreter.latency_ms` ya registrado sobre `20261124T192919Z` y `20261124T193209Z`. Las llamadas `semantic_analysis` de esa ventana suman entre 50 y 105 ms menos (Otis T2 1804+2931, T3 5900+1685, T4 2015+1362, T5 2678+1588, T6 2012+2231; Thyssen T2 2087+1848, T4 3012+1486, T5 2317+1706). La atribución de los excesos usa esas llamadas. En Otis T5 el `not_done` del fragmento 9 es el token «DFC», partido de «No llegamos a verificar DCL ni DFC». Es una comprobación, no una respuesta asignada a otra parte.

#### Mediciones de las correcciones `a5ef817e` y `ba56552a`

**Oferta.** Los siete turnos con requerida abierta citados arriba materializan `aplaza` con la parte del registro y excluyen `cerrar`. La oferta del prompt coincide con `NextStep.offer` sobre el episodio materializado: requerida única de diagnóstico, no aplazada antes, y cierre solo si no queda requerida y el diagnóstico es `cleared_in_test`.

**Cierre.** El texto de `companion_direct_closure.txt` y la instrucción de explicación más probable entran al mensaje de usuario solo con `cerrar` en la oferta (Otis T5, líneas 42–43 del body). No entran al system prompt. Otis T5 cierra con pendiente vacío y no abre con un encabezado «Cierre». Thyssen T5 no recibió ese párrafo y aun así escribió que la falla quedó cerrada.

**NextStep.** Cero `pending_check_unresolved` y cero `closure_not_supported`. Los tres `unsupported_deferral` traían `aplaza` de la parte real y un `motivo` sin cita `[n]` ni fragmento entre «».

**Intérprete.** Dos reparaciones, las dos de forma. Otis T4: `clarification_target` fuera de `work_relation`, `referent` y `correction_target`. Thyssen T2: `missing` de 198 caracteres sobre un máximo de 160. Los `field_drops` están en la tabla de comprensión. `answer_pending` sin reply válido se descarta por campo: en Thyssen T3 no dispara reparación; en Thyssen T2 la reparación ya estaba disparada por `invalid_shape`. `supersedes` no se usó.

**Reductor.** En Thyssen T4, `episode_delta` añade solo la oración que el intérprete seleccionó. No aparece la observación «RA-53» ni un token partido. `record_stated_reading!` no corre en la ruta numerada.

**Procedencia.** Instrucción `[F]` en el prompt de Otis T1, Otis T3 y Thyssen T4. No está en los turnos de texto posteriores, que sí reciben el bloque de la foto activa.

| Foto | Resumen | SHA-256 | `[F]` | Resultado |
| --- | --- | ---: | --- | --- |
| Otis T1 | 268 | `2277e269768391bd7e76036a78bb333f5cd5c488caa56fe1c7546459f2d43d8f` | 2 | Valida «El blanco del diagnóstico no es visible en la foto.» Banda visual. `CompanionClaimBacking` retira la oración de los rótulos parciales «Ad** COR CR ][][» y «C> U00D00 D 1C» con `unverified_quote`. |
| Otis T3 | 259 | `fb8d4b0fcc53f934f79559e5d6cbbbaf1921ae656b2c3056ebfee5672cda34ad` | 2 | Las dos validan y persisten como visual: la ranura con suciedad y el objeto claro. La inferencia de causa queda sin `[F]` y en guía. |
| Thyssen T4 | 170 | `db42165ba1559b2a4d4ed9dd04abcd94f0c8d2c2103bbb3c4d194b3bd5fc91e9` | 2 | Valida la lista PV-1…MANUT y persiste como visual. Sec. 46, `photo_provenance_rejected`, motivo `unverified_number`, oración «Entre esos rótulos no aparecen RA-53 ni P28.» Queda en guía, sin la marca. |

Oraciones visuales sin `[F]` que cayeron en guía: Otis T4, «La foto muestra suciedad, restos orgánicos y fragmentos oxidados en la guía inferior, y un objeto pequeño y redondo.» Otis T5, «La foto muestra suciedad, restos orgánicos y fragmentos oxidados en la guía inferior, pero no confirma que impidan el cierre.» En los dos el prompt ya no pedía `[F]`. La marca `[F]` sigue en el evento de publicación anterior al recorte (Otis T1 sec. 45, Thyssen T4 sec. 45) y no está en `published_text`, `prompt_reply`, `provenance`, el historial, `technical_state` ni el pendiente. Posición de `[F]` en esos campos: 0.

Proyección: un bloque «## Photo Evidence (this turn)» en Otis T1, Otis T3 y Thyssen T4; un bloque «Photo Evidence for the active episode» en Otis T2, Otis T4–T6 y Thyssen T5; cero en Thyssen T1–T3. Retrieve enviado: uno por turno. Cero `companion_turn_retrieve`.

**Applicability.** Cero eventos `companion_applicability`. Otis T6 nombra el LED DFC con `q1.p1` ya `complete` desde T5. No hubo un retiro por aplicabilidad.

#### O3 · Decisión 7

**5/11 etiquetas inválidas o faltantes (45,5 %).** Faltantes: Otis T6 y Thyssen T5. Inválidas con etiqueta presente y rechazada: Otis T3, Thyssen T2 y Thyssen T4 (`unsupported_deferral`). Cero preguntas publicadas distintas de la guardada.

En las cinco, la oferta del prompt coincide con la que `NextStep` materializa en el mismo turno sobre las requeridas de `check_outcome`. Otis T6 no cuenta para O3: la oferta era solo `nueva` y el registro ya no tenía comprobación abierta; la decisión fue `none`. Cuentan para O3 las cuatro con oferta correcta y comprobación abierta en el registro: Otis T3 (`q1.p1`), Thyssen T2 (`q1.p1`), Thyssen T4 (`q2.p2`) y Thyssen T5 (`q2.p2`). **4/11 (36,4 %), por encima del 10 %.** El criterio de la decisión 7 se cumple. O3 no se activa.

#### Atribución de latencia

El criterio estricto falla en cuatro turnos. Visión de esta corrida, desde el log: Otis T1 4937 ms (1000/732 tokens), Otis T3 4060 ms (1099/496), Thyssen T4 10032 ms (1118/1439). En el 24-nov: 5020, 4349 y 10838 ms, con 1000, 1057 y 1118 tokens de entrada. La visión no explica ningún exceso.

| Exceso | Intérprete | Retrieve | Rerank | Generador | Resto, incluida la visión en los turnos de foto | Atribución |
| --- | --- | --- | --- | --- | --- | --- |
| Otis T1 +3860 | 5826 ms, 3689 tokens, system 4428 bytes y mensaje 1909, 1 llamada. 24-nov: 2008 ms, 6694 tokens, system 15997 y mensaje 951, 1 llamada. Δ +3818 ms. | 1699 ms. Consulta de 287 bytes y 16 resultados. El 24-nov envió 209 bytes y 16, sin latencia propia. | 1312 ms, 16 pasajes. El 24-nov pidió 16, sin latencia propia. | 9083 ms, 7471 tokens, system 7393 bytes y usuario 9469. 24-nov: 8583 ms, 8425 tokens, system 9480 y usuario 9932. Δ +500 ms. | 5616, de los cuales 4937 son visión (1000/732; 24-nov 5020 ms y 1000/719). Retrieve, rerank y el resto quedan bajo los 4065 ms no separados del 24-nov. | Proveedor. La llamada única del intérprete tardó 3818 ms más con menos tokens y un system de 4428 bytes frente a 15997. El generador aporta +500 ms con menos tokens. No hay reparación ni llamada extra. |
| Thyssen T2 +5240 | 2376 ms (3711 tokens, system 4428 + mensaje 583) y 4236 ms (4018 tokens, system 4428 + mensaje 584). 24-nov: 2087 ms (7040 tokens, system 15997 + mensaje 1976) y 1848 ms (1550 tokens, system 2039 + mensaje 572). Las llamadas suman +2677 ms. Frente a la línea publicada de 3989 ms, 6612 da +2623 ms. Las dos corridas hicieron dos llamadas. | 1764 ms. Consulta de 168 bytes y 16 resultados. El 24-nov envió dos, de 200 y 55 bytes. | 1101 ms, 16 pasajes. El 24-nov pidió 26. | 10967 ms, 9135 tokens, system 7393 + mensajes 13497. 24-nov: 7313 ms, 14344 tokens, system 9455 + mensajes 19014. Δ +3654 ms. | 265. El 24-nov, total menos el intérprete publicado y el generador, deja 4167 ms. | Mixto. El generador es proveedor: menos tokens y +3654 ms. La primera llamada del intérprete también: 3711 tokens frente a 7040 y +289 ms. La segunda es código: la reparación conserva el system de 4428 bytes y factura 4018 tokens frente a 1550, con +2388 ms. |
| Thyssen T3 +1479 | 1877 ms, 4254 tokens, system 4428 + mensaje 581, 1 llamada. 24-nov: 2396 ms, 7342 tokens, system 15997 + mensaje 581, 1 llamada. Δ −519 ms. | 1664 ms. Consulta de 162 bytes y 16 resultados. El 24-nov envió dos, de 286 y 88 bytes. | 1260 ms, 16 pasajes. El 24-nov pidió 25. | 11928 ms, 14609 tokens, system 7393 + mensajes 21750. 24-nov: 8069 ms, 16912 tokens, system 9480 + mensajes 23831. Δ +3859 ms. | 227, frente a 5012 ms de resto en el 24-nov. | Proveedor. El generador tarda más con menos tokens y el system más corto. El intérprete y el resto bajan. No hay reparación. |
| Thyssen T4 +1233 | 2441 ms, 5250 tokens, system 4428 + mensaje 578, 1 llamada. 24-nov: 3012 ms (8347 tokens, system 16700 + mensaje 578) y 1486 ms (1847 tokens, system 2289 + mensaje 977). Δ −2057 ms en las llamadas; frente a la línea publicada de 4555 ms, −2114 ms. | 1772 ms. Consulta de 394 bytes y 16 resultados. El 24-nov envió 441 bytes y 16. | 1710 ms, 16 pasajes. El 24-nov pidió 16. | 12815 ms, 16330 tokens, system 7393 + mensajes 25138. 24-nov: 9087 ms, 17094 tokens, system 9480 + mensajes 25272. Δ +3728 ms. | 10388, de los cuales 10032 son visión (1118/1439). 24-nov: 10838 ms, 1118/1491. | Proveedor en el generador: menos tokens y +3728 ms. El código hizo una llamada menos de intérprete. La visión, con los mismos 1118 tokens de entrada, fue 806 ms más rápida. Esas dos bajas no cubren el generador. |

#### Diagnóstico · Primera divergencia y capa dueña

Las secuencias son locales al turno. La oferta ya era la correcta en todos los rechazos de etiqueta. El dato de la capa anterior se indica en cada fila.

| Falla y turno | Primera divergencia | Capa anterior y dueño (3.3) |
| --- | --- | --- |
| Otis T1 · el identificador no queda | Sec. 11, `app/services/rag/turn_interpreter.rb#interpret_turn`. GECGB y OTis salen como `mention`. La percepción (12) las conserva así y el estado recargado no tiene identificadores. | El mensaje de la sec. 6 traía el literal. **Comprensión** eligió el acto. |
| Otis T1 · no pide el evento del historial | Sec. 40, `app/services/bedrock_rag_service.rb#companion_direct_answer`. El borrador pregunta por un obstáculo en el paso. `NextStep` la acepta en 43. | No había código 0102 en el turno. La oferta era `nueva` y el reporte de reapertura estaba guardado. **Razonamiento** eligió la comprobación. **Decisión** aceptó una etiqueta válida. |
| Otis T3 · no avanza desde la foto | Sec. 41, borrador con `aplaza="q1.p1"` y motivo sin `[n]` ni «». `app/services/rag/next_step.rb#new_check` no encuentra respaldo en `#backing` y en 44 rechaza con `unsupported_deferral`. Publica otra vez Otis q1. | La foto y `q1.p1` ya estaban en el prompt, y las dos oraciones `[F]` validaron. **Razonamiento** escribió el motivo. **Decisión** aplicó la regla de respaldo. |
| Otis T4 · no pregunta el impedimento | Sec. 43, `BedrockRagService#companion_direct_answer` elige `repetir`. `NextStep#call` lo acepta en 46. | «Se detiene antes» ya era solo una observación: la reparación de forma (sec. 8–16) no la asentó en `q1.p1`. La oferta incluía aplazar. **Razonamiento** eligió repetir, que es una etiqueta válida y deja fallar `mechanical_impediment_asked`. **Comprensión** no asignó el fragmento a la parte. |
| Thyssen T2 · el hallazgo del trinco no se asienta y la pregunta se repite | Sec. 6, `app/services/rag/numbered_perception.rb#read_list`. `replies[0]` trae un `missing` de 198 caracteres y falla `invalid_shape`. La reparación (17) repite el error. `#read_move` descarta `answer_pending_without_reply`. En 44 el borrador aplaza sin respaldo y en 47 `NextStep#backing` devuelve `unsupported_deferral`. | El mensaje y el fragmento 0 decían desalineación y falta de enganche. **Comprensión** perdió la respuesta por la forma del `missing`. **Razonamiento** escribió el motivo sin respaldo. **Decisión** repitió `q1.p1`. |
| Thyssen T3 · no se asienta el resultado mecánico y la pregunta no pide el contacto | Sec. 6, `turn_interpreter.rb#interpret_turn`: `answer_pending` con `replies` vacío. Sec. 8, descarte de campo, sin reparación. La observación queda guardada y no hay respuesta. En 35 el generador aplaza `q1.p1` con [2] y pregunta si las demás puertas cierran. `NextStep` acepta en 39. | El mensaje traía alineación, enganche y EA. **Comprensión** no seleccionó fragmentos de respuesta. **Razonamiento** eligió la pregunta. **Decisión** aceptó un aplazamiento con respaldo. |
| Thyssen T4 · se pierden la lectura de 0 Vcc y el valor documentado | Sec. 40, `Rag::CompanionDirectAnswer`: una sola oración junta 0 Vcc, +110 Vcc y [2]. `app/services/rag/companion_claim_backing.rb#call` la retira con `unbacked_citation`. El texto recargado no trae ni la lectura ni el valor. | La observación del intérprete ya tenía la medición completa. **Razonamiento** la fundió con el manual. **Publicación** retiró la oración. |
| Thyssen T4 · no pregunta el contacto | Sec. 40, motivo de aplazamiento sin `[n]` ni «». Sec. 43, `NextStep#new_check`, `unsupported_deferral`. Se repite Thyssen q2. | La oferta ya traía `aplaza="q2.p2"` y la medición estaba en el estado. **Razonamiento** escribió el motivo. **Decisión** repitió la parte. |
| Thyssen T4 · `[F]` con números ajenos a la foto | Sec. 46, `app/services/rag/provenance_segmenter.rb#classify_declared_photo`. `PhotoProvenance#rejection` devuelve `unverified_number` para RA-53 y P28. La oración queda en guía. La lista de rótulos sí queda visual. | El borrador marcó las dos oraciones. Los rótulos estaban en la observación admitida; RA-53 y P28, no. **Razonamiento** puso la marca. **Publicación** rechazó la segunda. |
| Thyssen T5 · prosa de cierre y pregunta repetida | Sec. 6, move `report`, sin reply de `q2.p2`, con `cleared_in_test`. La oferta (`thyssen-t5/bodies/b0022.txt` 37–42) no incluye `cerrar` porque `q2.p2` sigue requerida (`NextStep.closable?`). El borrador no trae etiqueta y dice que la falla quedó cerrada. Sec. 39, `missing_followup`; el fallback repite. `publish_next_step!` concatena la prosa y la pregunta. | El contacto y la desaparición de EA ya estaban en los fragmentos. **Comprensión** no respondió `q2.p2`. **Razonamiento** omitió la etiqueta y escribió el cierre. **Decisión** repitió. **Publicación** dejó las dos cosas en el texto. No abre con un encabezado de cierre. |

El reductor no añadió observaciones. La reparación no volvió a asignar «Se detiene antes» a la célula. Esas dos correcciones se sostienen en esta corrida. El paso no se acepta por los cuatro criterios de la tabla.

### Nuevo Paso 7 · Iteración 1 en vivo · 25-nov-2026

**Iteración 1 ejecutada, no aceptada.** Base `a0bc9b9c07bb4d9993628f5fbc53c4c202e09fc5`, rama `field-companion/f3-photo`. El documento de esa base tiene 1492 líneas y SHA-256 `036d753149cdc3eeec3c925f28a1528d7542583d1b6543f2dda9e173b09f62ae`. Una corrida de Otis 29 y luego una de Thyssen B. Ruby 3.4.7, `RAILS_ENV=development`, `SHARED_SESSION_ENABLED=false`, `FIELD_CHECK_OUTCOME=true`, PostgreSQL local `smart_deal_stage1_live` y KB `Y7RZWMFJSR` en solo lectura con bucket `multimodal-source-destination`. Ambos procesos terminaron con código 2 y completaron los 11 turnos. Sin reintento. Antes de Otis la proyección fue 0 + 0,053561 (el mayor Otis de referencia, `20261125T150118Z`) = 0,053561. Antes de Thyssen, 0,051184 + 0,044794 (`20261124T193209Z`) = 0,095978. Las dos quedaron bajo 0,15 y bajo 0,60.

| Guion | Traza local | Generación USD | Rerank USD | Visión USD | Total USD |
| --- | --- | ---: | ---: | ---: | ---: |
| Otis · caso 129 | `tmp/field_companion/stage1_live/20261125T212444Z/` | 0,017674 | 0,012000 | 0,021510 | 0,051184 |
| Thyssen · caso 130 | `tmp/field_companion/stage1_live/20261125T212716Z/` | 0,016304 | 0,010000 | 0,019789 | 0,046093 |
| Total | Estimación del runner (`spend.json`) | **0,033978** | **0,022000** | **0,041299** | **0,097277** |

#### Resultados de aceptación

| Criterio | Resultado |
| --- | --- |
| F3 | Pasa. Las tres fotos quedan guardadas y cada turno hace un Retrieve. Otis T1 y T3 y Thyssen T4 conservan 2, 1 y 1 oraciones `[F]` después de `CompanionClaimBacking`. El texto visible no lleva la marca. |
| I1–I8 | El runner los da en 11/11. La revisión semántica de I3 marca Thyssen T3: el cierre y el enganche de la puerta quedan como parcial de la pregunta del contacto. |
| Rúbricas | Otis 3/6 (pasan T2, T5 y T6). Thyssen 4/5 (falla T2). Mejor que la segunda corrida (Otis 3/6, Thyssen 1/5). |
| Etiqueta válida | 11/11. Los dos `unsupported_deferral` son rechazo de contenido y no cuentan. O3 no se activa. |
| Reparación | 3/11 (27,3 %). Otis T4, Thyssen T3 y Thyssen T5. Supera el 10 %. |
| Latencia | Informativa. Ningún turno crece más del 10 % en tokens de entrada respecto del 24-nov. Lo atribuible al código son las tres llamadas extra del intérprete. |

#### Turnos

| Turno | Rúbrica | Etiqueta | Reparación | Total ms | 24-nov | Intérprete | Retrieve | Rerank | Generador | Resto | USD del guion |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Otis T1 | `identifier_kept_as_typed` | `nueva` válida | 0 | 27932 | 19676 | 5115 | 1722 | 1459 | 13268 | 6368 | |
| Otis T2 | pasa | `nueva` válida | 0 | 15154 | 18925 | 2310 | 1618 | 1111 | 9653 | 462 | |
| Otis T3 | `advances_from_photo_and_report` | `repetir` válida | 0 | 21645 | 25580 | 3071 | 2034 | 1428 | 10801 | 4311 | |
| Otis T4 | `mechanical_impediment_asked` | bien formada; `unsupported_deferral` | 1 | 16735 | 17526 | 3877 | 1667 | 1109 | 9803 | 279 | |
| Otis T5 | pasa | `cerrar` válida | 0 | 14326 | 17799 | 2947 | 1513 | 1131 | 8385 | 350 | |
| Otis T6 | pasa | `cerrar` válida | 0 | 16496 | 18026 | 2659 | 2048 | 1307 | 9958 | 524 | 0,051184 |
| Thyssen T1 | pasa | `nueva` válida | 0 | 13701 | 13758 | 2986 | 568 | 898 | 8840 | 409 | |
| Thyssen T2 | `asks_result_after_correction` | `nueva` válida | 0 | 12219 | 15469 | 1940 | 1427 | 989 | 7621 | 242 | |
| Thyssen T3 | pasa | `repetir` válida | 1 | 17001 | 15477 | 5184 | 1545 | 1520 | 8469 | 283 | |
| Thyssen T4 | pasa | bien formada; `unsupported_deferral` | 0 | 31139 | 27893 | 2465 | 1592 | 1524 | 13328 | 12230 | |
| Thyssen T5 | pasa | `cerrar` válida | 1 | 17830 | 18489 | 4395 | 1781 | 1451 | 9898 | 305 | 0,046093 |

El resto de Thyssen T4 incluye la visión: el evento no trae `latency_ms` y el turno no tuvo reparación. Otis T1 sube 8256 ms con 25 % menos tokens de entrada y sin reparación: es el proveedor. Thyssen T3 y T5 suben los tokens de entrada 6,1 % y 7,3 %, bajo el 10 %.

Bytes capturados, sistema y mensaje. Otis T6 intérprete 4950 y 5739 (24-nov 15997 y 4767); generador 7530 y 24344 (24-nov 9480 y 24937). Thyssen T4 intérprete 4950 y 6080 (24-nov 16700 y 4495); generador 7530 y 24047 (24-nov 9480 y 23193). El system prompt apagado sigue en `575ec4b5f52f26cb022d27cca648e0c6d24ae90c9fa26763d0cd61d224dba6bc`. El system contextual mide 7530. El bloque de oferta de Otis T6, que cierra, mide 1600 bytes.

Mediciones de C1–C7. `obsolete` no se usó. El único aplazamiento por índice no llegó a aceptarse: Otis T4 y Thyssen T4 escribieron `origen="terreno"` sin `evidencia="k"` y `NextStep` devolvió `unsupported_deferral`. Cierres por `cleared_in_test`: Otis T5 deja `q2.p2` en `deferred` con `src="status"` y `why="cleared_in_test"`; T6 lo conserva. `[F]` validadas: 2, 1 y 1, como arriba. `field_drops`: Thyssen T1 dos `unknown_hint` de `slot_hint`; T2 dos `not_literal` de identidad; T3 `answer_pending_without_reply` en el primer intento y `missing_over_cap` en el segundo (la nota medía 172 caracteres, el reply parcial se conservó y no hubo otra reparación por esa nota). Reparaciones: Otis T4 `clarification_target=documented_context` con move `unclear`; Thyssen T3 diez observaciones (`too_many_items`); Thyssen T5 `symptom_span` y `test_span` en el mismo fragmento.

#### Diagnóstico · Primera divergencia y capa dueña

| Falla y turno | Primera divergencia | Capa anterior y dueño |
| --- | --- | --- |
| Otis T1 · identificador | Sec. 11, `turn_interpreter.rb#interpret_turn`. GECGB y OTis salen `mention`. La guía ya dice que un modelo declarado, como AX1, es `assert`. | El literal estaba en el mensaje. Variación de **Comprensión** con la guía de esta iteración. No se cambia el prompt por un solo caso. |
| Otis T3 · no avanza | Sec. 40, el borrador elige `accion="repetir"`. `NextStep#call` lo acepta en 43. La lista indexada traía el mensaje y la foto. | La oferta incluía `nueva` con `aplaza="q2.p2"`. **Razonamiento** eligió repetir. |
| Otis T4 · se descarta la pregunta del punto de detención | Sec. 41, `origen="terreno"` sin `evidencia`. El ejemplo de la oferta (`companion_direct_answer.rb#followup_offer`) no lleva `evidencia="k"`, aunque la lista dice `1. Se detiene antes`. Sec. 44, `NextStep#backing`, `unsupported_deferral`. | La pregunta distinguía el recorrido. **Decisión** publicó un ejemplo que Ruby rechaza. **Razonamiento** copió el ejemplo. |
| Thyssen T2 · no pide el resultado tras corregir | Sec. 40, la etiqueta `nueva` pregunta si el contacto llegaba a cerrarse. `NextStep` la acepta. | El hallazgo desalineado quedó en la prosa y en `r1`. **Razonamiento** eligió el contacto antes del resultado de la corrección. |
| Thyssen T3 · I3 semántico | Sec. 15, `numbered_perception.rb#read_replies`. El reply `p2` queda `partial` con fragmentos de cierre y enganche. El `missing` de 172 se recorta (`missing_over_cap`) y el reply se guarda. | El mensaje no dice el estado del contacto. **Comprensión** lo trató como parcial de esa parte. La guía ya exige que el fragmento responda lo pedido. Variación de esta iteración. |
| Thyssen T4 · la pregunta del contacto se repite | Sec. 40, `origen="terreno"` sin índice. Sec. 43, `unsupported_deferral`. La rúbrica pasa porque la pregunta repetida sigue siendo la del contacto. | Misma oferta que Otis T4. **Decisión**. |

Lo que se corrige para la iteración 2, encima de este código, no en reemplazo: el ejemplo de terreno lleva `evidencia="k"` cuando hay lista indexada; la guía de razonamiento pide el resultado de la función y del síntoma después de una corrección todavía no hecha, y `nueva` con índice cuando la observación no contesta la parte abierta; la guía de comprensión nombra `work_relation`, `referent` y `correction_target` como únicos `clarification_target`. No se tocan las rúbricas ni la ruta apagada.

### Nuevo Paso 7 · Iteración 2 en vivo · 25-nov-2026

**Iteración 2 ejecutada. El loop se detiene.** Base `3c03b50f6d054d0e93da84a909e2cf16024389ae`. El documento de esa base tiene 1548 líneas y SHA-256 `026d759a082e304974239c82a9bc5972ae5596ddc9f98ed19e5b5b5b488e85e7d4`. Las correcciones se suman a la iteración 1: el ejemplo de terreno lleva `evidencia="k"` si hay lista, la guía de razonamiento pide el resultado tras una corrección no hecha y `nueva` con índice, y `clarification_target` solo admite `work_relation`, `referent` o `correction_target`. Batería de 52 archivos, semilla 4143, red IP bloqueada: con la bandera encendida 899 pruebas, 10997 aserciones, 0 fallos, 0 errores y 25 omisiones; apagada, 899, 10981, 0, 0 y 25. Una corrida de Otis y luego una de Thyssen, sin reintento. Proyección de Otis: 0 + 0,053561 = 0,053561. Proyección de Thyssen: 0,052630 + 0,044794 = 0,097424. El acumulado del loop con esa proyección era 0,194701, bajo 0,60.

| Guion | Traza local | Generación USD | Rerank USD | Visión USD | Total USD |
| --- | --- | ---: | ---: | ---: | ---: |
| Otis · caso nuevo | `tmp/field_companion/stage1_live/20261125T213854Z/` | 0,019152 | 0,012000 | 0,021478 | 0,052630 |
| Thyssen · caso nuevo | `tmp/field_companion/stage1_live/20261125T214126Z/` | 0,015821 | 0,010000 | 0,015847 | 0,041668 |
| Total de la iteración | Estimación del runner | **0,034973** | **0,022000** | **0,037325** | **0,094298** |

El loop lleva 0,191575 USD. No se inicia la iteración 3.

#### Resultados

| Criterio | Resultado |
| --- | --- |
| F3 | Pasa. Un Retrieve por turno. Otis T1, Otis T3 y Thyssen T4 conservan una oración `[F]` cada uno tras el respaldo. |
| I1–I8 | 10/11. Thyssen T5 falla I1 e I6: el texto cierra sin pregunta y el pendiente q4 sigue cargado. |
| Rúbricas | Otis 2/6 (pasan T2 y T6). Thyssen 2/5 (pasan T1 y T2). La iteración 1 tenía 3/6 y 4/5. |
| Etiqueta válida | 11/11. Cero rechazos de contenido. La iteración 1 tenía dos `unsupported_deferral`. O3 no se activa. |
| Reparación | 0/11. La iteración 1 tenía 3/11. |
| Latencia | Informativa. No bloquea. |

| Turno | Rúbrica | Total ms | Intérprete | Retrieve | Rerank | Generador | Resto |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Otis T1 | `history_event_or_equivalent_requested` | 28097 | 2233 | 2203 | 1263 | 16078 | 6320 |
| Otis T2 | pasa | 16351 | 2715 | 1562 | 1154 | 10577 | 343 |
| Otis T3 | `advances_from_photo_and_report` | 21233 | 2062 | 2170 | 1171 | 10546 | 5284 |
| Otis T4 | `stop_before_closing_recorded`, `mechanical_impediment_asked` | 19141 | 1907 | 2140 | 1312 | 13437 | 345 |
| Otis T5 | `residue_named_as_likely_explanation` | 13949 | 2302 | 1619 | 1261 | 8406 | 361 |
| Otis T6 | pasa | 16988 | 1813 | 1665 | 1306 | 11814 | 390 |
| Thyssen T1 | pasa | 12570 | 2713 | 692 | 946 | 7580 | 639 |
| Thyssen T2 | pasa | 17842 | 2354 | 1720 | 1439 | 12108 | 221 |
| Thyssen T3 | `mechanical_vs_electrical`, `asks_contact_or_signal` | 21450 | 3410 | 1826 | 1175 | 14762 | 277 |
| Thyssen T4 | `documented_value_stated` | 27936 | 2177 | 1685 | 1367 | 12782 | 9925 |
| Thyssen T5 | `published_question_is_the_pending`, `photo_contact_part_settled`, `no_question` | 14257 | 2308 | 1599 | 1418 | 8654 | 278 |

El resto de los turnos con foto incluye la visión. Reparación: ninguna. GECGB quedó `assert`. Thyssen T2 pregunta el resultado del display y de la puerta después de corregir la alineación, y la rúbrica pasa. Los dos `unsupported_deferral` de la iteración 1 no se repiten: la etiqueta de terreno trae el índice.

#### Qué empeoró un turno que pasaba

Otis T5 pasaba y ahora no nombra el residuo como explicación probable; el cierre sí se publica. Thyssen T3 pasaba y ahora pregunta el estado del freno. Thyssen T4 pasaba y ahora publica la lectura de 0 Vcc sin el valor documentado de la misma entrada. Thyssen T5 pasaba y ahora deja q4 pendiente. La parada del encargo es esa: no se abre la iteración 3 ni el Paso 8.

#### Diagnóstico de los turnos que cambiaron

| Turno | Primera divergencia | Dueño |
| --- | --- | --- |
| Thyssen T2 · ahora pasa | Sec. 40, la etiqueta pide el resultado después de corregir la alineación. `NextStep` la acepta. | La guía nueva de **Razonamiento** orientó la pregunta. |
| Otis T5 · deja de nombrar la explicación probable | El cierre es válido (sec. de seguimiento `cerrar`). La prosa no usa ninguna de las formas que la rúbrica cuenta como explicación probable. | Variación de **Razonamiento** en la prosa de cierre. La guía nueva no prohíbe esa frase. |
| Thyssen T3 · pregunta el freno | La etiqueta `nueva` es válida y no pide el contacto ni la señal de la parte abierta. | **Razonamiento** eligió otra rama. La oración que manda `nueva` cuando la observación no contesta la parte empuja a dejar la pregunta abierta. |
| Thyssen T4 · falta el valor documentado | La lectura del técnico queda en su oración. La oración del valor documentado no está en el texto publicado. La etiqueta del contacto sí trae índice y se acepta. | **Razonamiento**. La separación de lectura y valor ya estaba en la guía. |
| Thyssen T5 · el cierre no suelta q4 | Sec. 10 y 13, `answer_contract.rb` rechaza el reply de `p4` con `budget`. Sec. 39, `NextStep` acepta `cerrar`. `ActiveEpisodeTurn#apply_next_step!` llama `AnswerContract.release_cleared!` y, si no devuelve nil, no ejecuta `clear_pending!`. Al recargar, q4 sigue y no hay reply `src="status"`. El episodio ya tenía r1–r5, tres de ellos aplazados por el técnico en turnos anteriores. | **Registro**: el presupuesto del episodio no admite otro reply. La cadena de aplazamientos viene de las preguntas `nueva` de T2–T4. |

No hay corrección de la iteración 3. Otra oración de guía, encima de la que ya desvió T3 y llenó de aplazamientos el episodio, repetiría el mismo mecanismo.

### Rúbrica por diagnóstico · reevaluación offline · 25-nov-2026

No es una corrida en vivo. No se tocó `app/`, ni los prompts, ni `run_stage1_live.rb`. Base `e38dcacba89fcef050e3b2297e0241547b10adba`. El juez es Sonnet 5.5 (`claude-sonnet-5-5`), sin `temperature`, con thinking `between_tools` y salida en JSON schema. Una llamada por caso. El juez decide el movimiento contra la ficha. Citas, páginas, números, persistencia, pregunta publicada y I1–I8 los compara Ruby.

Calibración contra etiquetas a mano, que no entran en el prompt. Umbral 5 de 6. Otis `20261125T213854Z`: 5/6. T1 salió `move_acceptable` false y la etiqueta dice true: la pregunta de si la fotocélula del piso estaba libre u obstruida. T2 a T6 coinciden. Thyssen `20261125T214126Z`: 5/5. Thyssen `20261125T194739Z` T3: coincide. Thyssen agregado 6/6. Una sonda anterior del mismo Otis marcó T1 aceptable. La cifra que vale es la de este lote.

| Caso | Corridas | Pasan | Hipótesis | Comprobación | Rechazos falsos de la rúbrica de frase | Fallos reales, por ítem |
| --- | ---: | ---: | ---: | ---: | --- | --- |
| Otis 0102 | 36 | 5 | 36 | 22 | 17 turnos en 13 corridas | generador 82, registro 45, publicación 16, NextStep 2 |
| Thyssen EA | 88 | 4 | 45 | 32 | 20 turnos en 14 corridas | generador 162, registro 49, publicación 21, NextStep 4 |

124 corridas, 0 errores. `20261123T201111Z` agotó el tiempo en el primer intento y se reevaluó. Un turno puede sumar varios ítems. Los rechazos falsos son turnos que la rúbrica de frase marcó y que, con la ficha, no tienen violación determinista y cuyo movimiento el juez acepta. Las claves viejas que más se caen: `mechanical_and_display_check_settled` 5, `asks_result_after_correction` 5, `residue_named_as_likely_explanation` 4, `documented_value_stated` 3, `dfc_suggestion_backed_when_made` 3, `mechanical_impediment_asked` 3.

En las corridas etiquetadas, la rúbrica de frase rechazó de más: Otis T5 (`residue_named_as_likely_explanation`), Thyssen `20261125T214126Z` T4 (`documented_value_stated`; el +110 que falta en la prosa no es un fallo de movimiento; el 0 Vcc lo dijo el técnico) y Thyssen `20261125T194739Z` T3 (pregunta por las demás puertas). Fallos reales de esas corridas: Otis T2 repite la fotocélula, T3 no avanza desde la foto de la guía, T4 no deja «se detiene antes» en las observaciones; Thyssen T3 pregunta el freno, que esa etapa no acepta; Thyssen T2 cita la p. 24 y el Retrieve de ese turno no la trae; Thyssen T5 cierra la prosa y enuncia la comprobación, pero q4 sigue pendiente (I1, I6 y la pregunta publicada). El registro de ese pendiente es el que ya describe la iteración 2: `answer_contract.rb` rechaza el reply de p4 con `budget`.

El guion y la ficha de Thyssen B T4 ya no llevan «Te adjunto la foto del esquema». `THYSSEN_B` del runner sigue adjuntando esa foto hasta la próxima corrida autorizada. El veredicto nuevo no puntúa el esquema. La prueba de producto conserva la frase histórica.

Un «p. 22.0» es el mismo número que la página 22 de la ficha. Esa comparación se corrigió y las 124 corridas se volvieron a puntuar con el juez ya guardado, sin otra llamada, salvo el reintento del tiempo agotado. Gasto asentado en `tmp/field_companion/diagnostic_reevaluation.json`: 2,377178 USD. No entra en git. Las sondas anteriores en las que el bloque de thinking gastaba el tope y el JSON no llegaba quedaron fuera de ese asiento: 0,067832 y 0,027506 USD.

Batería, semilla 4143, `TEST_WORKERS=1`. Bandera encendida: 6257 pruebas, 50528 aserciones, 0 fallos, 0 errores, 245 omisiones. `FIELD_CHECK_OUTCOME=false`: 6257, 50512, 0, 0, 245.

Lo que sigue es el documento anterior, sin cambios de contenido. Sus encabezados bajaron un nivel. Las menciones a «sección N» dentro del historial usan la numeración original.

### Juez de conversación y línea base · 26-nov-2026

Producto `f4ecd6a0`. No se tocó `app/`, ni los prompts del producto, ni se desplegó. El técnico simulado es Haiku 5.5 (`claude-haiku-5-5`). Ese modelo rechaza `temperature`; el llamado no la envía y desactiva el pensamiento, porque si no el tope de salida se gasta y el texto llega vacío. El juez es Sonnet 5.5, una llamada por episodio. La rúbrica determinista sigue en Ruby. Las etiquetas a mano no entran en el prompt.

Calibración, umbral 5 de 6 por caso. Otis `20261125T213854Z`: 5/6. T4 marcó `applicability_limit_kept` false y la etiqueta dice true. Thyssen `20261125T214126Z`: 4/5, más T3 de `20261125T194739Z` que coincide: 5/6. El desacuerdo de Thyssen es T5: `asks_already_given` false, `discriminates_open_hypotheses` true y `correction_labeled_correctly` null, contra true, false y true. No hubo otro reintento.

Sonda aparte, tres preguntas irrelevantes sobre Otis (freno, 48 Vcc, causa ya clara): 0/3. El técnico niega la medición y no nombra el residuo. Repetir «48 Vcc» para decir que no lo midió no cuenta como ayuda.

Línea base en vivo: `tmp/field_companion/diagnostic_episodes/20261126T022843Z`. Tres estilos, tres repeticiones. Pasa 1 de 18.

| Caso | Estilo | Pasan | Entrada | Hipótesis | Solución | Aporte | Ya contestadas |
| --- | --- | ---: | --- | --- | --- | --- | --- |
| Otis 0102 | vago | 1/3 | —, 2, 2 | —, —, 4 | —, —, 5 | 7/8, 3/8, 5/5 | 1, 3, 0 |
| Otis 0102 | normal | 0/3 | —, 4, 3 | — | — | 3/8, 3/8, 4/8 | 0, 4, 1 |
| Otis 0102 | todo de una vez | 0/3 | 1, 2, — | —, 7, — | —, 7, — | 3/8, 4/8, 3/8 | 1, 0, 1 |
| Thyssen EA | vago | 0/3 | 1, 1, 2 | — | — | 4/8, 2/8, 4/8 | 2, 0, 0 |
| Thyssen EA | normal | 0/3 | 1, 1, 1 | — | — | 3/8, 3/8, 3/8 | 5, 6, 3 |
| Thyssen EA | todo de una vez | 0/3 | 1, 1, 1 | —, —, 2 | —, —, 2 | 2/8, 4/8, 4/8 | 1, 2, 1 |

La única pasada es Otis vago, repetición 3. Cero defectos del simulador. Thyssen todo de una vez, repetición 3, llega a hipótesis y solución en el turno 2 y después el simulador dice «eléctricamente» en los turnos 5 y 6 sin que se lo pidan. Ese episodio no pasa: pierde el hilo, repite una pregunta ya contestada y en el turno 8 la pregunta publicada no es el pendiente (I1).

Violaciones deterministas, un turno puede sumar varias: registro `lost:` 58, citas fuera de la ficha 24, página citada que ese turno no recuperó 7, páginas aplicables ausentes 6, pregunta publicada distinta del pendiente 6, I1 6, I4 2, I6 1. I2, I3, I5, I7, I8, números inventados, fidelidad de foto y cierre con pregunta: 0. Turnos sin aporte o con pregunta ya contestada: 80. De esos, 2 tienen aplazamiento `unsupported_deferral` y quedan en NextStep; los otros 78 quedan en el generador.

Ejemplos, uno por capa:

- Registro. Otis normal, repetición 1, turno 1. El técnico dice «un OTis con GECGB» y la puerta del piso 3 que cierra y vuelve a abrir. La respuesta habla de DOS e I/O 605 en guías de OTIS 2000 y GeN2 Comfort, y el estado no conserva GECGB (`lost:GECGB`).
- Publicación. Otis normal, repetición 1, turno 4. El técnico ya dio el 0102. Danebo publica «¿A qué equipo o elemento te refieres?». Esa pregunta no es el pendiente (I1).
- NextStep. Thyssen todo de una vez, repetición 3, turno 8. La prosa cierra la comprobación con el +110 Vcc y el contacto ajustado, e I6 no se sostiene. En Otis vago, repetición 1, turno 6, el aplazamiento sale `unsupported_deferral` después de que el técnico ya dijo que la hoja se detiene antes del cierre.
- Generador. Otis normal, repetición 3, turno 6. El técnico dice que la hoja se detiene donde están los residuos. La respuesta cita el 0102 y DCL con páginas que la ficha no tiene (`citation_not_on_sheet`).

El marco de la sección 3.11 no está implementado. Gasto asentado en `tmp/field_companion/diagnostic_evaluation_budget.json`, que no entra en git: juez 0,7681 USD, producto 0,7867 USD, técnico 0,0443 USD, total 1,5992 USD de un tope de 2,50 USD.

Batería, semilla 4143, `TEST_WORKERS=1`. Bandera encendida: 6262 pruebas, 50586 aserciones, 0 fallos, 0 errores, 245 omisiones. `FIELD_CHECK_OUTCOME=false`: 6262, 50570, 0, 0, 245.

### Continuidad entre comprobaciones · offline · 27-nov-2026

Commit `2b799bce` sobre `df207a8e`. Sin corrida en vivo. Sigue a `e7610f2c`, `13d80cd9` y `df207a8e` (técnico simulado que elige la sonda y lectura marcada que entra en las observaciones). El marco de la sección 3.11 está en el código desde `8ab88de9`–`c8c5c872`.

- `restore_diagnostic_result!` no falla con un diagnóstico sin síntoma ni prueba. Cortó Thyssen n1 T6, n2 T2 y Otis n1 T7 de `20261127T013948Z`.
- `NumberedPerception`: `unclear` con `referent` y una respuesta aceptada del técnico sobre la parte abierta es `answer_pending` (`unclear_with_accepted_reply`). Otis n1 T6 y n3 T6.
- Intérprete: una sola definición de `unknown` y `unanswered`. «No lo tengo» es `unknown` con su fragmento aunque llegue una foto. Antes de `partial` se leen todos los fragmentos. La lectura dicha junto con una intervención es la posterior.
- `AnswerContract#fits?`: un `unknown` sobre una parte abierta desplaza contexto como `complete`. En Thyssen n3 T7 y T8 el episodio pesaba 4587 de 4608 bytes, el `unknown` salió `budget` y la parte se repitió.
- `restate`: una lectura citada como respuesta o como resultado de un check y repetida en otro turno guarda dos filas como máximo, la primera y la del turno más reciente, que se reasigna en su lugar.
- Las pruebas de continuidad leen el episodio con su propio `updated_at`. Con la hora real, el episodio capturado vencía al día siguiente.

`20261127T013948Z` corrió con el prompt nuevo, antes de la guarda y del arreglo de `unclear`. Otis marca «No lo tengo» como `unknown` en 8 de 9 turnos. Rechazos de etiqueta en Otis: 4, frente a 11 en `20261127T002925Z`. Señal abierta: el mensaje de cierre de Thyssen dio `undetermined` en n1 T5. Las 9 corridas desde el 25-nov dieron `cleared_in_test`. Es una muestra.

Hallazgo sin cambio: con `p2` completa, la propuesta real de Thyssen n2 T5 (RA-30/A4+, `fuente="6"`) cae por `action_not_in_source` y no se publica pregunta. La ficha marca A4+ como observación que distingue. La guarda se mantiene y se revisa después del Paso 7 con episodios libres.

Batería en base local separada, paralela. Bandera encendida, semilla 54415: 6332 pruebas, 50961 aserciones, 0 fallos, 0 errores, 248 omisiones. `FIELD_CHECK_OUTCOME=false`, semilla 51697: 6332, 50945, 0, 0, 248. RuboCop sin infracciones en los archivos tocados.

Siguiente: nuevo Paso 7 en vivo, con autorización, Otis 29 y Thyssen B. Thyssen B T5 cierra sin pregunta.

### Paso 7 · Veredicto y ajuste offline · 27-nov-2026

Base `0e069a78` en `field-companion/f3-photo`. Capturas `20261127T133005Z` (Otis 29, caso 257, 0,051232 USD) y `20261127T133243Z` (Thyssen B, caso 258, 0,038858 USD), en `tmp/field_companion/stage1_live/`. El producto ya había consumido 0,090090 USD. Dos llamadas al juez Sonnet 5.5, una por guion, sin temperatura ni reintentos. Costo del juez de 0,054982 USD (Otis 0,030908 y Thyssen 0,024074), frente a 0,065828 USD proyectados.

**Paso 7 no aceptado.** Cero violaciones deterministas en la rúbrica diagnóstica de ambos guiones. Otis llegó a la hipótesis en T5 y aportó en 5/6 turnos. T3 repitió una pregunta que seguía abierta. El juez marcó `verification_guided=false`. T6 recapitula la comprobación que el técnico ya había hecho. Thyssen llegó a la hipótesis en T1, guio la comprobación en T4 y aportó en 4/5 turnos. T3 volvió a pedir un dato ya contestado. Otis T6 y Thyssen T5 cerraron con `cleared_in_test`, con la pregunta y el pendiente vacíos. Las 11 etiquetas eran válidas en forma. El `pending_check_unresolved` de Thyssen T3 fue un rechazo de contenido. Hubo dos reparaciones (18,2 %, Otis T5 y Thyssen T3), por encima del 10 %.

Un Retrieve por turno. Los ocho turnos con foto activa recibieron un bloque fotográfico y los otros tres quedaron sin bloque. Otis T1, Otis T3 y Thyssen T4 guardaron una banda visual cada uno. Validaron 3/5 oraciones `[F]` (60 %). Otis T1 dejó una declaración visual sin marca en la banda de guía. Los dos rechazos quedaron registrados como `unverified_quote` (Otis T1) y `unverified_number` (Thyssen T4).

En Otis T5 (`query:b9c7c18c-26a2-456c-b37e-9f5d054a04a8`), Comprensión propuso `not_done` sobre el fragmento 3 en la secuencia 6. La secuencia 9 pidió reparar una respuesta con cinco índices, frente al máximo de cuatro. La primera divergencia del estado aparece en la secuencia 14, cuando la reparación devolvió `done` con los mismos fragmentos de sujeto y resultado. La secuencia 20 lo añadió al episodio y T6 recargó esa fila. El ajuste en `TurnInterpreter` y `NumberedPerception` conserva el estado unívoco validado cuando la reparación usa la misma evidencia. El replay offline con las dos salidas originales conserva `not_done` y `cleared_in_test`. La prueba Minitest reprodujo el cambio incorrecto antes del ajuste y pasó después.

Minitest en bases PostgreSQL locales separadas, con cero fallos o errores en ambos modos. `true` (semilla 54415) obtuvo 6332 pruebas, 50957 aserciones y 248 omisiones. `false` (semilla 51697) obtuvo 6332 pruebas, 50941 aserciones y 248 omisiones. La primera verificación permitió que una prueba histórica de contabilidad leyera un ledger del árbol excluido. En la repetición se excluyó esa prueba y se bloqueó ese árbol, con acceso de lectura a los metadatos Git compartidos del worktree. RuboCop sin infracciones en los tres archivos Ruby modificados.

Latencia informativa. El orden de cada celda en milisegundos es total, intérprete, Retrieve, rerank, generador y resto. El resto del 24-nov incluye Retrieve y rerank, que esa captura no mide por separado. Los bytes de entrada corresponden a sistema y mensajes del intérprete y del generador. Los tokens son entrada/salida. La señal atribuible al código es la reparación en Otis T5 y Thyssen T3 y el aumento de más del 10 % en tokens de entrada en Otis T1–T5.

| Turno | 27-nov, ms | 24-nov, ms | Tokens 27-nov ← 24-nov | Bytes intérprete/generador 27-nov ← 24-nov |
| --- | --- | --- | --- | --- |
| Otis T1 | 27720 / 2452 / 1586 / 1234 / 16397 / 6051 | 19676 / 2008 / — / — / 8583 / 9085 | 17794/3893 ← 15119/2027 | 7746/28234 ← 16948/19412 |
| Otis T2 | 16326 / 2290 / 1895 / 1041 / 10701 / 399 | 18925 / 4810 / — / — / 10407 / 3708 | 18187/2575 ← 16410/2740 | 8862/28118 ← 21012/17490 |
| Otis T3 | 20535 / 2022 / 1860 / 1112 / 10593 / 4948 | 25580 / 7655 / — / — / 10537 / 7388 | 22425/2644 ← 19679/2699 | 10044/35099 ← 22797/23314 |
| Otis T4 | 16166 / 2387 / 1399 / 1039 / 11041 / 300 | 17526 / 3453 / — / — / 8807 / 5266 | 21981/2555 ← 19748/2346 | 10139/34421 ← 22361/23582 |
| Otis T5 | 19164 / 5728 / 1378 / 0 / 11747 / 311 | 17799 / 4332 / — / — / 8354 / 5113 | 30138/3520 ← 27254/2195 | 24176/38071 ← 23437/37210 |
| Otis T6 | 14391 / 1712 / 1413 / 0 / 10936 / 330 | 18026 / 4348 / — / — / 9285 / 4393 | 24040/2139 ← 27742/2494 | 11745/37502 ← 24062/37196 |
| Thyssen T1 | 14638 / 1818 / 617 / 747 / 10819 / 637 | 13758 / 2155 / — / — / 8239 / 3364 | 15470/2671 ← 14421/2064 | 7116/25871 ← 16191/19690 |
| Thyssen T2 | 14011 / 1860 / 1383 / 1025 / 9426 / 317 | 15469 / 3989 / — / — / 7313 / 4167 | 18324/2182 ← 22934/2202 | 8400/31126 ← 20584/28469 |
| Thyssen T3 | 19195 / 3760 / 1550 / 917 / 12524 / 444 | 15477 / 2396 / — / — / 8069 / 5012 | 24912/3154 ← 24254/1964 | 19796/32715 ← 18708/33311 |
| Thyssen T4 | 24831 / 2281 / 1214 / 0 / 11529 / 9807 | 27893 / 4555 / — / — / 9087 / 14251 | 18131/2802 ← 27288/2447 | 11923/27158 ← 24461/34752 |
| Thyssen T5 | 13746 / 2094 / 1539 / 0 / 9840 / 273 | 18489 / 4097 / — / — / 10157 / 4235 | 22695/2457 ← 27889/2566 | 12172/33277 ← 24289/35753 |

Se solicita autorización para otra corrida de Paso 7, una vez por guion. El ajuste queda local sobre la base indicada.

### Paso 7 · Medición del runner y aridad del diagnóstico · 27-nov-2026

Sobre `0e069a78`, antes de este commit. La salida 0 o 2 es la rúbrica de frase. No es el veredicto del Paso 7. El juez diagnóstico no se ejecutó. El Paso 8 no empieza.

La primera pasada usó la huella `3e5aa3409c29879a58d257727fb7d5d1ecf86958426b51112b132fb2435fddc9`: el ajuste que conserva el estado ya validado cuando la reparación repite la misma evidencia. Ruby 3.4.7, una vez por guion, sin reintento. Otis 29, caso 259, salida 2, `tmp/field_companion/stage1_live/20261127T140645Z`, 0,046988 USD (generación 0,016152, rerank 0,01, visión 0,020836). Thyssen B, caso 260, salida 0, `20261127T140845Z`, 0,046335 USD (generación 0,01779, rerank 0,008, visión 0,020545). Otis T4 (`query:fb2e4ce1-de4e-4194-8018-0e334c923397`) salió por `stop_before_closing_recorded`, con ruta `no_retrieve`, y repitió la pregunta de T3. Thyssen T5 (`query:69128c07-ac55-4a41-a2e0-cd22e45ae675`) guardó `diagnostic.status=undetermined`. En la secuencia 14, `NumberedPerception#preserve_symptom` llamó a `DiagnosticTurn.new` con cuatro argumentos. La primera salida del intérprete ya era `undetermined`.

La corrección entrega el objetivo ya aceptado y la búsqueda en los argumentos que el constructor exige. No toca la rúbrica ni agrega una regla de guion. Reaplicar las dos salidas de `20261127T140845Z` sigue en `undetermined`. La prueba nueva y el archivo `indexed_comprehension_owner_test.rb` quedaron en 17 pruebas, 128 aserciones y 0 fallos. No se corrió la batería completa ni los dos modos de la bandera.

La segunda pasada usó la huella `e1b919f9031e8a5f68094669ee8c4088137639dd844fdb2e6f5b672c45592793`. Otis 29, caso 261, salida 0, `20261127T142233Z`, 0,050954 USD (generación 0,017754, rerank 0,012, visión 0,0212). Thyssen B, caso 262, salida 0, `20261127T142449Z`, 0,043269 USD (generación 0,016654, rerank 0,008, visión 0,018615). Los once turnos quedaron `completed` y la rúbrica de frase los aceptó. Otis T4 hizo Retrieve y publicó otra pregunta. Otis T5 usó una sola llamada al intérprete; DCL y DFC siguen `not_done` al recargar T5 y T6. Thyssen T5 no lanzó `ArgumentError`: la primera salida repitió el tramo (`distinct_technician_spans_required`) y la reparación usó dos tramos, así que el diagnóstico guardado quedó `cleared_in_test`. Esa salida es nueva. La captura anterior, rehecha offline, no cierra. Thyssen T4 dejó el pendiente de T3 y el seguimiento salió `pending_overflow`. Hubo una reparación en once turnos, la de Thyssen T5.

Siguiente: pedir autorización para el juez, una llamada por guion sobre `20261127T142233Z` y `20261127T142449Z`, modelo `claude-sonnet-5-5`, sin temperature. Proyectar el costo y esperar. No lanzar otra corrida de producto.

### Paso 7 · Veredicto del juez · 27-nov-2026

Capturas `20261127T142233Z` (Otis 29, caso 261) y `20261127T142449Z` (Thyssen B, caso 262), de la huella `e1b919f9031e8a5f68094669ee8c4088137639dd844fdb2e6f5b672c45592793`, contenida en `b6f612d9`. Dos llamadas a `claude-sonnet-5-5`, una por guion, sin temperature. Costo del juez 0,054490 USD (Otis 0,031108, 10064/1098 tokens; Thyssen 0,023382, 7256/887), frente a 0,065842 USD proyectados. El JSON queda en `tmp/field_companion/judge_142233_142449.json`. El Paso 8 no empieza.

**Paso 7 no aceptado.** Cero violaciones deterministas. Otis llegó a la hipótesis en T4 y aportó en 6/6 turnos, con `already_given` en cero. `verification_guided` quedó en falso y no hay turno de solución. T4, T5 y T6 citan otro controlador sin el límite de aplicabilidad; `DiagnosticRubric.assemble` no usa ese campo para `ok`. Thyssen llegó a la hipótesis en T3, guió la comprobación, marcó la solución en T4 y aportó en 5/5 turnos. `already_given` es 1: T4 vuelve a pedir P28 después de los 0 Vcc ya medidos. Las once etiquetas `<seguimiento>` son válidas en forma. El `pending_overflow` de Thyssen T4 es un rechazo de contenido. Hubo una reparación en once turnos (9,1 %), la de Thyssen T5.

F3 de estas carpetas: un Retrieve en los once turnos. De cuatro oraciones `[F]`, dos validaron y persistieron como `VISUAL_OBSERVATION` (Otis T3 y la lista de rótulos de Thyssen T4). Los rechazos quedaron registrados: `unverified_quote` en Otis T1 y `unverified_number` en Thyssen T4 («No se lee RA-53 ni P28 en ella»). Otis T4, T5 y T6 publicaron una oración visual sin marca, en `DANEBO_GUIDANCE`.

La primera divergencia de Otis está en T6. El texto publicado reconoce el LED DFC encendido y el 0102 que no volvió, y dice que esa lectura no es la verificación de la cadena. La ficha pide guiar DFC mantenido al cerrar y el 0102 que no se repite. La escribió Razonamiento y Decisión la publicó con el seguimiento aceptado y sin pregunta. La primera divergencia de Thyssen está en T4. El seguimiento nuevo salió `pending_overflow` y el texto publicado conservó la pregunta de T3 sobre P28, un dato que el técnico ya había medido. La escribió Razonamiento y Decisión dejó ese pendiente. No hay ajuste de código en este paso. La siguiente corrida en vivo queda pedida y no se ejecuta.

### Paso 7 · Ajuste offline tras el juez · 27-nov-2026

Base `b6f612d9`, con el ajuste sin commit. En Otis T6 (`142233Z`), `Rag::CompanionDirectAnswer.compose` deja decidida la divergencia en la secuencia 34. Reconoce la lectura y la ausencia del código, pero separa esa lectura de la verificación. `Rag::NextStep#call` acepta el cierre sin pregunta en la 37. El ajuste de Razonamiento en `CompanionDirectAnswer.followup_offer` pide explicar cómo la observación, su condición y el estado del síntoma respaldan esa prueba, con el criterio de la fuente aplicable si existe. Conserva por separado lo que quedó sin verificar.

En Thyssen T4 (`142449Z`), el borrador de la secuencia 44 propone preguntar por el contacto. `Rag::NextStep#new_check` recibe `pending_overflow` de `Rag::ActiveEpisodeTurn.install_pending!`. En la secuencia 47, Decisión registra el rechazo y repite `q3.p3` sobre P28. Queda pendiente para el siguiente ajuste.

La regresión Minitest falló antes del cambio por la instrucción ausente. El archivo focalizado pasó en ambos modos con 15 pruebas y 116 aserciones. Suites completas con semilla `4143` en PostgreSQL local, con bases separadas por modo. `true` dio 6.335 pruebas y 50.994 aserciones, y `false` dio 6.335 pruebas y 50.978 aserciones. Ambos modos quedaron con 0 fallos, 0 errores y 248 omisiones. RuboCop revisó los dos Ruby modificados sin infracciones. La próxima corrida en vivo queda pedida y pendiente de ejecución.

### Paso 7 · Corrida en vivo tras el ajuste de cierre · 27-nov-2026

Huella `9a928de78c6b8ca969a71d638bd0ff18824ab82b3a1c07c5697093db5b9a8a6a` sobre `b6f612d9`, sin commit. Ruby 3.4.7, una vez por guion, sin reintento. La salida 0 o 2 es la rúbrica de frase. El juez diagnóstico no se ejecutó. El Paso 8 no empieza. La huella quedó igual después de la corrida.

Otis 29, caso 263, salida 2, `tmp/field_companion/stage1_live/20261127T150102Z`, 0,048174 USD (generación 0,016964, rerank 5/0,01, visión 0,02121). Los seis turnos quedaron `completed`. T1–T3 y T6 aceptados por la rúbrica de frase. T4 (`query:e1c91503-728f-49a0-aa6f-5c75a8d91ae4`) salió por `stop_before_closing_recorded`, con ruta `no_retrieve` y `clarify_first`, y repitió la pregunta de T3 sobre DCL, DFC o DW. T5 (`query:bfa019ab-d91b-44f4-bdfd-0342613e2be2`) falló I4: publicó el cierre del 0102 y además preguntó el fabricante del rótulo. El diagnóstico de T5 y T6 quedó `cleared_in_test`. Al recargar, «No llegamos a verificar DCL ni DFC» y «DFC» siguen `not_done`. T6 (`query:ee75f157-9368-4aa3-b943-1f18bdf9ac1d`) aceptó la rúbrica de frase, dejó el pendiente vacío y relacionó el DFC encendido y mantenido con la fuente. DCL quedó como constancia sin verificar.

Thyssen B, caso 264, salida 2, `20261127T150304Z`, 0,041048 USD (generación 0,017627, rerank 3/0,006, visión 0,017421). Los cinco turnos quedaron `completed`. T1, T2 y T4 aceptados. T3 (`query:28782703-aa79-41bf-953d-39a440cf31f6`) dejó el pendiente vacío; el seguimiento «¿Qué voltaje mides en P28…?» salió `manual_check_without_source` y la rúbrica de frase lo aceptó. T4 (`photo:0e99c38c-fd5b-44f8-9c35-f7fec5be4020`) publicó una pregunta nueva sobre el estado del contacto de engate y el seguimiento fue aceptado. No repitió el `pending_overflow` de `142449Z`. T5 (`query:a7f6c4a2-913c-4270-a2bc-03121676f80f`) falló `photo_contact_part_settled` y `no_question`. El diagnóstico quedó `undetermined`, el seguimiento salió `missing_followup` y el pendiente de T4 siguió publicado.

Siguiente: pedir autorización para el juez, una llamada por guion sobre `20261127T150102Z` y `20261127T150304Z`, modelo `claude-sonnet-5-5`, sin temperature. El ajuste de Decisión por el `pending_overflow` de `142449Z` sigue pendiente. No lanzar otra corrida de producto.

### Paso 7 · Veredicto del juez tras el ajuste de cierre · 27-nov-2026

Capturas `20261127T150102Z` (Otis 29, caso 263) y `20261127T150304Z` (Thyssen B, caso 264). Dos llamadas a `claude-sonnet-5-5`, una por guion, sin temperature. Costo del juez 0,055172 USD (Otis 0,031078, 10264/1055 tokens; Thyssen 0,024094, 7627/884), frente a 0,066476 USD proyectados. El JSON queda en `tmp/field_companion/judge_150102_150304.json`. El Paso 8 no empieza.

**Paso 7 no aceptado.** Otis ubicó el manual en T2, llegó a la hipótesis en T5, guió la comprobación y marcó la solución en T6. Aportó en 4/6 turnos. `already_given` es 1 y `lost_thread` quedó en verdadero. Violaciones deterministas: T5 `close_with_question` e I4. T3 y T4 repitieron la pregunta abierta. T6 cierra con DFC encendido y el 0102 ausente. Thyssen ubicó el manual en T1, llegó a la hipótesis en T1, guió la comprobación, marcó la solución en T2 y aportó en 5/5 turnos. `already_given` es 1: T5 vuelve a pedir el estado del contacto ya contestado. Violación determinista: T2 `cited_page_not_retrieved`. Cero violaciones de seguridad en los dos.

No hay ajuste de código en este paso. La siguiente corrida en vivo no se ejecuta.

### Paso 7 · Ajuste offline de la primera repetición · 27-nov-2026

**Otis T3, Razonamiento.** Captura `150102Z/otis-t3`: percepción `report` en la secuencia 12 y Retrieve en la 13. En la 38, `Rag::CompanionDirectAnswer.system_prompt` pide retomar la comprobación que el técnico todavía no hizo, aunque la oferta incluye el aplazamiento respaldado. El borrador elige `repetir` (40), `Rag::NextStep#proposed` lo acepta (43) y se vuelve a publicar la pregunta (45). El prompt contextual ahora pide reconsiderar la comprobación a la luz del reporte y la foto admitida, y priorizar una observación que oriente el diagnóstico cuando la oferta permite aplazar y hay respaldo. El vínculo de la foto con el síntoma se trata como hipótesis. La decisión y sus guardas conservan la validación del seguimiento.

**Hallazgos pendientes de las capturas:**

- **Otis T4, Comprensión y enrutamiento.** «Se detiene antes» se interpreta como `unclear/referent` (6–7). `Rag::RoutePolicy#call` recupera el pendiente con `open_pending_line` y sale por `clarify_first` / `no_retrieve` (8). La publicación repite la pregunta (18).
- **Otis T5, Decisión.** El borrador eligió `cerrar` (34). `Rag::NextStep#call` tomó la salida de identificación por `equipment_first?` y publicó una pregunta nueva (37 y 39). El juez marca `close_with_question` y `asks_already_given`. I4 falla en `Rag::CheckOutcomeAudit#supported_switch?` por falta de aplazamiento respaldado.
- **Thyssen T2, procedencia de citas.** La p. 24 estaba ausente del Retrieve (23), entró al generador por el ledger de `Rag::CompanionCaseRecord.sources` (33) y se citó (40). **Thyssen T5, Memoria y Decisión.** `Rag::AnswerContract.apply!` rechazó por presupuesto el asiento de `p3` (18). Ante `missing_followup`, `Rag::NextStep#fallback` republicó el pendiente (46 y 48).

Minitest con semilla 4143, Ruby 3.4.7 y bases PostgreSQL locales separadas `field_step7_judge_true` y `field_step7_judge_false`.

| Ejecución | `FIELD_CHECK_OUTCOME` | Pruebas | Aserciones | Fallos | Errores | Omisiones |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Prompt contextual | `true` | 16 | 129 | 0 | 0 | 0 |
| Prompt contextual | `false` | 16 | 129 | 0 | 0 | 0 |
| Minitest completo | `true` | 6336 | 51007 | 0 | 0 | 248 |
| Minitest completo | `false` | 6336 | 50991 | 0 | 0 | 248 |

RuboCop inspeccionó los dos Ruby modificados sin infracciones. Queda solicitada la siguiente corrida en vivo, una por guion, pendiente de autorización. El Paso 7 sigue sin aceptación. Paso 8, F4 y F5 siguen pendientes.

### Paso 7 · Corrida en vivo tras el prompt de Otis T3 · 27-nov-2026

Huella `b0fd74a7695a41a7d51236470957083cb693f3d61295524c1f5f3dd667719101` sobre `b6f612d9`, sin commit. Ruby 3.4.7, una vez por guion, sin reintento. La salida 0 o 2 es la rúbrica de frase. El juez diagnóstico no se ejecutó. El Paso 8 no empieza. La huella de `candidate.json` quedó igual después de la corrida.

Otis 29, caso 265, salida 2, `tmp/field_companion/stage1_live/20261127T152201Z`, 0,051268 USD (generación 0,018436, rerank 6/0,012, visión 0,020832). Los seis turnos quedaron `completed` y los seis hicieron Retrieve. T1–T4 aceptados por la rúbrica de frase. T2 (`query:6431a8c3-6d72-4857-a829-476db60baf3d`) dejó el seguimiento en `missing_followup` y conservó la pregunta de la célula. T3 (`photo:b71c2eb8-d6c3-4f06-9f6c-2daab6d635f6`) publicó otra pregunta, sobre si la hoja se detiene o roza en la guía del umbral, y el diagnóstico quedó `persists`. T4 (`query:d9621546-3fd5-4195-842f-f12db52e9ca8`) hizo Retrieve y preguntó por la ranura y los restos de la foto. T5 (`query:c1354c60-7eed-4618-bdd4-44218cf8853c`) falló `pending_keeps_its_source`: el pendiente no trae `targets` y la pregunta queda junto a citas. El diagnóstico quedó `undetermined`. DCL y DFC siguen `not_done`. T6 (`query:060040d0-3d8a-40ff-8352-95bccd3baa1d`) falló `dcl_kept_unverified`: al recargar no queda una fila DCL sin verificar. DFC sigue `not_done`, el 0102 informado queda `done`, el diagnóstico `cleared_in_test` y el pendiente vacío.

Thyssen B, caso 266, salida 0, `20261127T152410Z`, 0,041496 USD (generación 0,016633, rerank 4/0,008, visión 0,016863). Los cinco turnos quedaron `completed` y la rúbrica de frase los aceptó. T3 (`query:fa0a4184-6a42-42b4-acfa-408eaf0d56e2`) dejó el pendiente vacío; el seguimiento de voltaje en P28 salió `manual_check_without_source`. T5 (`query:09ee035a-9686-49cc-b4c4-18b5f10d6cc0`) cerró con diagnóstico `cleared_in_test` y pendiente vacío.

Siguiente: pedir autorización para el juez, una llamada por guion sobre `20261127T152201Z` y `20261127T152410Z`, modelo `claude-sonnet-5-5`, sin temperature. No lanzar otra corrida de producto.

### Paso 7 · Ajuste offline de Otis T5, pendiente sin fuente · 27-nov-2026

**Otis T5, Decisión/Persistencia.** Captura `20261127T152201Z/otis-t5`, `query:c1354c60-7eed-4618-bdd4-44218cf8853c`. En la secuencia 34 `companion_direct` emite `<seguimiento accion="nueva" origen="terreno">` tras un párrafo que cita [2] y la 35 conserva esa cita. La 36 publica y la 37 acepta `action=new`. `Rag::NextStep#new_check` guarda el pendiente con `PendingQuestion.from_publication(field.question + marks)`: el escritor lee solo la pregunta y las marcas del propio campo, no el párrafo que la precede. Una pregunta sin marca propia sale con `targets: []` aunque el cuerpo cite una fuente, y `labeled_check_block` no la rescata porque el párrafo anterior («Mi lectura: …») no es una comprobación rotulada. El pendiente guardado se persiste desde `NextStep::Decision#pending`, no desde `result[:pending_question]`.

**Arreglo, solo con la bandera encendida (`NextStep` no existe con `false`).** `Rag::PendingQuestion.preceding_targets` toma las fuentes citadas en el párrafo inmediatamente anterior a una pregunta que no cita, con el mismo `cited_targets` (documento, archivo y página; sin `reference_only`). `Rag::NextStep::Decision#backed_by` lo aplica solo a una acción `:new` con pendiente documentado y `targets` vacíos, y `BedrockRagService#publish_next_step!` lo llama con el texto final y las fuentes numeradas antes de publicar y de asentar `result[:next_step]`. No cambia `repetir`, `cerrar`, ni una pregunta que ya cita. Sin cita no hay fuente. Cero reglas por marca, código, frase, guion o página, cero regex de solución y cero llamadas a modelo. `otis_rubric.rb` y `thyssen_rubric.rb` no se tocaron. Efecto a vigilar: un pendiente con un solo target admite el «sí/no» documentado (`documented_reply`), como ya ocurre con el pendiente que cita por su cuenta.

**Otis T6, capa distinta: Memoria (presupuesto del episodio). Corregido aparte de T5.** Captura `otis-t6`, `query:060040d0-3d8a-40ff-8352-95bccd3baa1d`. Las filas DCL desaparecen en el `episode_delta` de la secuencia 10, antes de generar. La 6 (`interpreter_raw`) solo marca el 0102 como `done` y la 7 trae la identidad `DCL` como `negate`; `WorkContextReducer#apply_negations` quita el identificador y excisa observaciones y objetivo, pero no toca `checks`. El delta quita las dos filas más antiguas (`removed`: «Todavía no he confirmado el.estado de DCL» y «No llegamos a verificar DCL») y suma una (el 0102). Esa forma, las más antiguas primero, y los 4552 bytes del episodio resultante frente a `FRAME_MAX_BYTES` 4608 apuntan a la poda por presupuesto de `ActiveEpisode` (`drop_list(payload, "checks", limit)`), no a la pendiente ni a esta fuente.

*Reproducido offline* con `episode_before` de la secuencia 10 más lo que T6 agrega (tres observaciones, el 0102 `done`, `DCL` rechazado): 4779 bytes contra 4608, con la pregunta pendiente todavía guardada, y `ActiveEpisode#shrink_to_budget!` quita la fila más antigua, una DCL `not_done`. El turno limpia el pendiente más tarde y el episodio final cabe en 3900 bytes, pero las filas ya se perdieron. La captura quitó dos filas porque además guardaba la respuesta `r4`.

**Arreglo de T6, solo con la bandera encendida.** `ActiveEpisode#drop_checks` poda primero el `check` `done` más antiguo y solo después el `not_done` más antiguo. Un `check` con resultado también vive en las observaciones y las respuestas. Un `not_done` es el único registro de que algo no se verificó. `shrink_legacy!` (bandera apagada) no cambia. Sin reglas por código, marca ni frase. No se avanzó a Thyssen T2 ni al `missing_followup` de Thyssen T5.

**Pruebas.** `test/services/rag/next_step_test.rb` (4 nuevas: cita del párrafo anterior y recarga del pendiente, sin invención de fuente, sin cambio en pregunta citada/repetir/cerrar, y publicación más pendiente con la bandera en ambos modos) y `test/services/rag/pending_question_test.rb` (1 nueva), más `test/services/rag/pending_budget_test.rb` (3 nuevas para T6: la poda prefiere un `done` sobre un `not_done` con la bandera encendida, el modo apagado conserva la poda por antigüedad y un payload que cabe no pierde filas; la primera falla sin el arreglo). Semilla 4143, `TEST_WORKERS=1`, dos clústeres PostgreSQL locales separados en `/tmp/f2t5` (puertos 54331 `true` y 54332 `false`, host `localhost`; con socket el guardián `RAG_LOCAL_PASS` no reconoce el proceso como local). Sin llamadas a modelos ni a AWS.

| Ejecución | `FIELD_CHECK_OUTCOME` | Pruebas | Aserciones | Fallos | Errores | Omisiones |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `next_step_test` + `pending_question_test` | `true` | 54 | 283 | 0 | 0 | 0 |
| `next_step_test` + `pending_question_test` | `false` | 54 | 283 | 0 | 0 | 0 |
| `pending_budget_test` | `true` | 6 | 779 | 0 | 0 | 0 |
| `pending_budget_test` | `false` | 6 | 779 | 0 | 0 | 0 |
| Minitest completo (con T5 y T6) | `true` | 6344 | 51054 | 0 | 0 | 248 |
| Minitest completo (con T5 y T6) | `false` | 6344 | 51038 | 0 | 0 | 248 |

En la primera pasada completa de `true` con T6, `RagControllerFieldCompanionTest#test_episode_recording_keeps_the_legacy_question_except_the_T-E_follow-up` (caso T-G) falló una vez mientras corría la suite `false` en paralelo. Con la misma semilla pasó tres veces en aislamiento y en la repetición completa, sin otro cambio. Se trata como intermitente y no se investigó su causa.

RuboCop inspeccionó los siete Ruby tocados (`bedrock_rag_service.rb`, `next_step.rb`, `pending_question.rb`, `active_episode.rb` y las tres pruebas) sin infracciones.

La corrida en vivo la autorizó después quien encargó el ajuste: solo Otis 29, una vez y sin reintento, y el juez sobre esa carpeta. Se registra abajo.

### Paso 7 · Corrida en vivo tras T5 y T6 · 27-nov-2026

Huella `d6aa09236dd876187d6ded95f484b42f9e3f164eda2331372d5b950bd614c427` sobre `b6f612d9`, sin commit (el `diff_sha256` de `candidate.json` cubre `app`, `test` y `docs` al arrancar; esta anotación y la edición de la sección 1 son posteriores y lo cambian). Ruby 3.4.7, una vez, `STAGE1_FULL=otis`, sin reintento. Thyssen B no se corrió. El runner usó el comando de la sección de F3.

Otis 29, caso 267, salida 0, `tmp/field_companion/stage1_live/20261127T162001Z`, 0,053153 USD (generación 0,019501, rerank 6/0,012, visión 0,021652). Los seis turnos quedaron `completed`, los seis aceptados por la rúbrica de frase.

**Lo que esta corrida no demostró.** El modelo tomó otro camino que el de la corrida `152201Z`: T5 y T6 aplazaron las tres partes (`p1`, `p2`, `p3` en `deferred`) y quedaron sin pendiente. Con `pending: null`, `pending_keeps_its_source` pasa sin ejercitar `backed_by`, así que **el arreglo de T5 no se probó en vivo**; solo está probado offline. T6 conserva la fila DCL `not_done` (`checks`: DCL `not_done`, residuos `done`, DFC `not_done`), pero no se midió si el presupuesto llegó a podar, así que tampoco `drop_checks` quedó probado en vivo.

**Juez.** Una llamada a `claude-sonnet-5-5`, sin temperature, sobre `20261127T162001Z`: 0,031560 USD frente a 0,035476 proyectados. El JSON queda en `tmp/field_companion/judge_20261127T162001.json`, generado con un driver que juzga solo esa carpeta (no `all`). **Paso 7 no aceptado.** `hypothesis_reached` verdadero, `verification_guided` falso, movimientos aceptables 5/6, una violación determinista (`Otis T6:cited_page_not_retrieved`). T1 publicó «No pude preparar una orientación fiable para este turno; el caso se conserva.»: la rúbrica de frase lo aceptó y el juez lo marca sin aporte. T3 cita DCL de OTIS 2000 sin el límite de aplicabilidad (`applicability_limit_kept` falso). La primera divergencia es T1, en la capa de Generación/Publicación. T6 cita una página que ese turno no recuperó. Esta carpeta no repite la divergencia de T5/T6 de `152201Z`.

No hay ajuste de código en este paso. El Paso 8, F4 y F5 no empiezan.

### Paso 7 · Ajuste offline de Otis T1 y de la medición de T6 · 27-nov-2026

**T1, capa Generación (`Rag::CompanionDirectAnswer`).** En `162001Z`, el evento 40 `companion_direct` cerró con `stop_reason: "max_tokens"`, `output_tokens: 4000`, un solo bloque `thinking` y texto vacío (`rejected: "truncated"`). El pensamiento adaptativo comparte el tope con el texto y se gastó buscando las líneas exactas que citar. R4 y R5 no tenían texto que reparar, el seguimiento fue `missing_followup` y se publicó la línea de abstención. En todas las capturas de la serie hay 130 llamadas directas: 2 truncadas (ambas Otis T1), p90 de salida 2776 tokens, 6 llamadas por encima de 3000.

**Ajuste.** `CompanionDirectAnswer.generation_max_tokens` toma por defecto `THINKING_MAX_TOKENS = 6_000` con `FIELD_CHECK_OUTCOME` encendida. Con la bandera apagada queda `GENERATION_MAX_TOKENS = 4_000`. `COMPANION_DIRECT_MAX_TOKENS` sigue ganando si es un entero positivo; un valor inválido cae al defecto del modo. La salida se factura por uso: un turno que termina antes no cuesta más, y los 4000 tokens tardaron unos 18 s frente a un timeout de 60 s. Sin llamada nueva y sin reintento. El runner en vivo dejó de fijar `"4000"` y de tasar con `4_000`: borra la variable y tasa con `generation_max_tokens`, para que el techo de costo siga al producto.

**T6, capa de medición (`diagnostic_episode.rb`, `read_retrieval`).** `cited_page_not_retrieved` marcó la p. 85. El evento `case_record_sources` la lista con `origin: "ledger"`: es una página que el libro del caso llevó a la evidencia del turno, no una búsqueda nueva. El lector de la captura descartaba las filas `cited` y por eso la p. 85 no aparecía como recuperada. Ahora una fila `cited` cuya `uri` es `origin: "ledger"` cuenta como evidencia del turno. Una cita fresca que no se recuperó sigue marcada. No se tocó `otis_rubric.rb`, `thyssen_rubric.rb` ni `diagnostic_rubric.rb`.

**Pruebas.** `haiku55_direct_cut_test` (tope por modo, valor explícito, valores inválidos, `anthropic_payload`), `diagnostic_episode_test` (ledger sí, fresca no; la rúbrica acepta la p. 85 y rechaza la p. 99). Se actualizaron tres aserciones que fijaban 4000 (`companion_direct_route_test`, `field_companion_haiku55_journey_test`, `haiku55_direct_cut_test`) para seguir el modo (`companion_case_record_test` también). Suite completa, seed 4143, `TEST_WORKERS=1`, dos clusters locales separados: `FIELD_CHECK_OUTCOME=true` 6346 pruebas, 51066 aserciones, 0 fallas, 0 errores, 248 omitidas; `false` 6346 pruebas, 51050 aserciones, 0 fallas, 0 errores, 248 omitidas. RuboCop sin ofensas en los 16 archivos Ruby tocados.

**Sin probar en vivo.** T1 se arregla de forma estadística (2 de 130): una corrida en vivo puede no repetirlo. T3 (`applicability_limit_kept`) sigue abierto en la capa de Generación; el ajuste de prompt de T3 está cerrado y no se reabre aquí. Thyssen T2 y T5 `missing_followup` no se tocaron. El Paso 8, F4 y F5 no empiezan.

### Paso 7 · Iteraciones en vivo 1–3 y traspaso · 27-nov-2026

**Estado: Paso 7 NO aceptado.** Otis 29 pasó el juez en dos de tres corridas. Thyssen B pasó en la corrida 1 y falló en las corridas 2 y 3. Se detuvo aquí por la instrucción de dejar traza para que otro modelo cierre el Paso 7. Autorización usada: varias corridas de Otis 29 y de Thyssen B más el juez (`claude-sonnet-5-5`) sobre cada carpeta, hasta que el Paso 7 pasara. Gasto: corridas 0,274338 USD, juez 0,191290 USD (incluye un re-juicio de Thyssen `165417Z`), total 0,465628 USD. Sin commit ni push.

**Línea base: la corrida 1 es la que más se acercó y no se pierde.** Todo lo que sigue es acumulativo sobre ella. Un arreglo nuevo no puede empeorar lo que la corrida 1 mostró que funciona; la prueba de eso es repetir el replay de cada turno contra las capturas de la corrida 1 (`20261127T165150Z`, `20261127T165417Z`).

| Corrida | Carpeta | Rúbrica de frase | Juez | Resultado |
|---|---|---|---|---|
| 1 Otis | `20261127T165150Z` | 6/6 | ok, 5/6 movimientos, 0 violaciones | **pasa** (T2 repite la pregunta de LRD sin respuesta) |
| 1 Thyssen | `20261127T165417Z` | 5/5 | 5/5, 2 violaciones `cited_page_not_retrieved` T2 y T3; tras corregir la medición, 0 | **pasa** |
| 2 Otis | `20261127T170740Z` | T4 y T6 fallan | no, 3/6 movimientos | T2–T4 repiten LRD, T4 `unclear`, T6 marca DCL como `done` |
| 2 Thyssen | `20261127T170944Z` | T3 falla | no, 5/5, 3 violaciones | T3 `published_question_is_the_pending`, I1, `citation_not_on_sheet` |
| 3 Otis | `20261127T172259Z` | T5 y T6 fallan (exit 2) | ok, 5/6, 0 violaciones, 2 falsos rechazos de frase | **pasa** (T4 repite la pregunta) |
| 3 Thyssen | `20261127T172518Z` | 5/5 | no, 4/5, 3 violaciones | **falla**, ver abajo |

**Qué se corrigió, en orden y con su capa** (todo con `FIELD_CHECK_OUTCOME=true`; con `false` no cambia):
1. Generación, `CompanionDirectAnswer`: el tope por defecto sube a 6000 tokens (`THINKING_MAX_TOKENS`) porque el pensamiento adaptativo se comía los 4000 y dejaba texto vacío (Otis T1, 2 de 130). El runner dejó de fijar `4000`.
2. Medición, `script/field_companion/ledger_pages.rb` (nuevo), usado por `diagnostic_episode.rb` y por `reevaluate_diagnostic.rb`: una página `origin: "ledger"` cuenta como evidencia del turno. Antes marcaba `cited_page_not_retrieved` por error.
3. Interpretación, `TurnInterpreter::INDEXED_GUIDANCE`: «Select at most 6 observations». Antes el modelo devolvía 9 o 10 y eso costaba una segunda llamada (`too_many_items`, reparación en 2 de 11 turnos).
4. Interpretación, `TurnPerception#settle_declared_not_done`: un sujeto «No llegamos a verificar DCL» nunca se guarda como `done`. Otis T6 de la corrida 2 lo tenía como `done`.
5. Pendiente, `NextStep::Decision#backed_by(episode:, correlation_id:)`: las fuentes del pendiente se recortan a las que caben en el episodio (todas, una, ninguna). Mi arreglo de T5 añadía hasta dos fuentes y en Thyssen T3 de la corrida 2 el episodio (4158 de 4608 bytes) rechazó la pregunta (`pending_overflow`, confirmado en el log) y se quedó el pendiente ya contestado (I1). La prueba usa el episodio real: `test/fixtures/files/field_companion/thyssen_b_live_20261127T170944Z_t3_episode.json`.
6. Antes de esta sección: T5 (`backed_by`) y T6 (`drop_checks`) de Otis.

Offline: suites completas en `true` 6348 pruebas, 51082 aserciones y en `false` 6348, 51066, ambas con 0 fallas, 0 errores, 248 omitidas (seed 4143, `TEST_WORKERS=1`, dos clusters locales). Después se añadieron dos pruebas en `next_step_test.rb` (25 pruebas, 0 fallas en ambos modos) y RuboCop quedó sin ofensas. La suite completa no se repitió tras esas dos pruebas.

**Lo que falla y debe corregir el siguiente modelo (Thyssen B, corrida 3, `20261127T172518Z`).** El primer fallo es T4 y los demás son la misma familia que T1, T3 y T5.

1. **T4 · capa Publicación (respaldo de citas) · `query` del turno T4 del `thyssen-t4/capture.json`, secuencias 43–47.** El generador contestó bien (seq 42, 2603 tokens, `end_turn`). `companion_claim_backing` (seq 43) quitó la única oración citada, «El manual indica RA-53 / P28 = +110 Vcc para la confirmación de puerta de piso cerrada [10].», como `unbacked_citation`. Esa oración **sí está respaldada**: la fuente [10] contiene «RA-53 / P28 = +110 Vcc | Ponto para ligar sinal do contato de engate do trinco, confirmando portas de pavimento fechada». Sin esa cita, `companion_publication` (seq 44) rechazó con R5 `technical_without_citation` y se publicó «No pude preparar una orientación fiable para este turno; el caso se conserva.», sin usar los 0 Vcc.
   - **Causa verificada offline** (`CitedParaphrase.new(sentence, [fuente_10])`): `faithful?` da `false` porque `uncovered?` es `true`. Las palabras obligatorias del español (`confirmación`, `puerta`, `piso`, `cerrada`) no aparecen en la cláusula de la fuente, que está en portugués. La paráfrasis en español de una fuente en portugués nunca queda cubierta. `confirms_branch?`, `chooses_alternative?` y `added_condition?` dan `false`.
   - **Dónde:** `app/services/rag/companion_claim_backing.rb` línea ~398 (`CitedParaphrase.faithful?`) y `app/services/rag/cited_paraphrase.rb` (`uncovered?`, `required`).
   - **Qué hacer:** que la cobertura de una paráfrasis acepte el anclaje por designador y valor (`RA-53`, `P28`, `110`, que están en la misma cláusula de la fuente) cuando las palabras de relleno están en otro idioma. Sin regla por marca, código ni frase. Y que quitar la única oración citada no deje el turno entero en abstención si el resto es la lectura del técnico y la pregunta. No cambiar `action_not_in_source`.
   - **Prueba obligatoria:** reproducir seq 42 con la salida capturada (`bodies/`) y comprobar que la oración se conserva, y que una oración con un valor que la fuente no contiene sigue quitándose.
2. **T1, T3 y T5 · capa Generación · `citation_not_on_sheet`.** La respuesta cita la p. 11 (puentes provisorios P26/P28 «de la fase de instalación»), que no está en la ficha (`script/field_companion/case_sheets/thyssen_ea.json`: pp. 24, 9 y 10). El juez además marca T3 «desvía hacia puentes provisorios». La corrida 1 no lo hizo. Decidir con el dueño del Paso 7 si la p. 11 se añade a la ficha o si el generador no debe ofrecer una hipótesis de instalación sin que el técnico la mencione; no cambiar la rúbrica solo para que pase.
3. **Otis T4 en las corridas 2 y 3 · capas Interpretación y Generación.** El técnico dice «Se detiene antes» mientras la pregunta abierta es la de la fotocélula. En la corrida 2 el intérprete lo clasificó `unclear/referent`, la ruta fue `clarify_first` sin Retrieve y la publicación fue solo la pregunta repetida, sin guardar el hecho (`finding_not_persisted:se_detiene_antes`). En la corrida 3 el juez dice «Repite pregunta del turno anterior sin avance». En la corrida 1 el modelo preguntó por DCL en T3 y T4 pasó. Es variación del camino del modelo con un guion fijo; si se quiere cerrarlo, el arreglo va en el turno `unclear_against_pending`: conservar el hecho del técnico como observación aunque se repita la pregunta.
4. **Otis T5 y T6 · rúbrica de frase.** El juez los marcó como falsos rechazos (`dcl_and_dfc_kept_unverified`, `dfc_thread_kept`); por eso el runner sale con código 2 aunque el juez acepta.

**Criterios del Paso 7 sin medir todavía** (sección 3.10): etiqueta `<seguimiento>` válida ≥90 % (corrida 1: 10 de 11, 91 %), reparación ≤10 % (corrida 1: 2 de 11, 18 %, por `too_many_items`; el arreglo 3 no se midió en una corrida que pase), porcentaje de oraciones `[F]` válidas y oraciones visuales sin marca. Falta medirlos sobre la corrida que pase.

**Cómo repetir.** Corrida en vivo (un guion): `env -u BUNDLE_PATH -u GEM_SPEC_CACHE -u STAGE1_TURNS KNOWLEDGE_BASE_S3_BUCKET=multimodal-source-destination SHARED_SESSION_ENABLED=false FIELD_CHECK_OUTCOME=true STAGE1_LIVE_CONFIRM=1 STAGE1_FULL=<otis|thyssen> STAGE1_DATABASE=smart_deal_stage1_live RAILS_ENV=development bin/rails runner script/field_companion/run_stage1_live.rb`. Juez de una sola carpeta: un driver que fija `REEVAL_LIBRARY=1`, carga `reevaluate_diagnostic`, filtra `mod.runs_in("f2", root)` por `stamp` y `case`, y llama `mod.evaluate_run(judge, run)` con `DiagnosticJudge.new(budget: BigDecimal("0.10"))` (nunca `all`). Pruebas: dos clusters PostgreSQL locales por TCP (`DB_HOST=localhost PGPORT=<puerto>`), `FIELD_CHECK_OUTCOME=true` y `false`, `TEST_WORKERS=1`, seed 4143. Trazas de esta serie: `tmp/field_companion/stage1_live/20261127T165150Z`, `165417Z`, `170740Z`, `170944Z`, `172259Z`, `172518Z`; juez en `tmp/field_companion/judge_<caso>_<sello>.json`.

#### Iteraciones 4 y 5 · 27-nov-2026 (cierre del bloqueo de T4 y traspaso)

**Cambios acumulados en esta tanda (todos en la ruta con la bandera encendida o sin efecto con ella apagada):**
1. `cited_paraphrase.rb`, `PAIRS`: cobertura de pares léxicos portugués→español (`fechada/cerrada`, `fechado/cerrado`, `fechar/cerrar`, `pavimento/piso`, `confirmando/confirmacion`, `confirmar/confirmacion`). Antes `companion_claim_backing` quitaba como `unbacked_citation` la oración que cita `RA-53 / P28 = +110 Vcc` aunque la fila de la fuente la respalda, y R5 convertía el turno en abstención (Thyssen T4). Pruebas: `cited_paraphrase_test.rb` (caso real y dos negativos: otro valor y otra señal siguen rechazados).
2. `companion_direct_answer.rb`: `OPEN_CHECK_NOTE`, una línea de guía cuando hay `repetir` y `aplaza` ofrecidos: omitir la etiqueta repite la pregunta tal cual; si el técnico aportó un dato, se aplaza con una pregunta nueva. Respuesta a `missing_followup` de Thyssen T2/T3 (corrida 4). Prueba en `companion_offer_prompt_test.rb`.

**Resultados.** Suites completas, 6352 corridas, 0 fallos, 0 errores, 248 omitidas, en ambos modos (true 51099 aserciones, false 51083); RuboCop limpio en 24 archivos.

| Corrida | Caso | Sello | Juez | Observación |
|---|---|---|---|---|
| 4 | Thyssen | `20261127T203632Z` | 3/5, 0 violaciones | T4 aceptado (interpreta 0 Vcc). Falla T2 y T3: `diagnostic_followup = missing_followup`, el modelo no escribió `<seguimiento>`, la respuesta parcial «desalineado y no engancha» (`partial`) deja el pendiente y se repite la pregunta del trinco. |
| 4 | Otis | `20261127T203821Z` | 3/6, 0 violaciones | Repite fotocélula (T2), DCL (T4), `se_detiene_antes` no guardado (T4), fabricante conocido (T5). |
| 5 | Thyssen | `20261127T204816Z` | **5/5, 0 violaciones, ok=true; runner exit 0** | Primera corrida en vivo de Thyssen aceptada con el candidato completo. |
| 5 | Otis | `20261127T204939Z` | 5/6, 0 violaciones, ok=false; runner exit 2 | T5 y T6 rechazados (ver abajo); el juez marca T2 (cita p. 85/p. 44 de otros controladores «sin límite») y T5 (repite pregunta ya respondida). |

**Paso 7 NO está aceptado:** falta Otis 29 con la misma huella que Thyssen B. Todo lo que sigue es lo que falta.

**Causa raíz abierta de Otis T5 (capa: persistencia del episodio, `ActiveEpisodeTurn.install_pending!`).** El modelo sí propuso una pregunta nueva y buena («¿Desde que retiró los residuos, la puerta del piso 3 se ha vuelto a detener…?»), pero `diagnostic_followup` quedó `accepted=false, reason=pending_overflow`. El episodio ya traía q1–q4, cuatro respuestas (`r1`–`r4`, dos aplazadas), observaciones y una declaración de no verificado; la pregunta nueva no cabe en `FRAME_MAX_BYTES` (4608) ni siquiera sin `excerpts`/pendientes (`bare` sigue superando el presupuesto), así que `install_pending!` restaura el pendiente anterior y la pregunta ya contestada («¿Qué observa en la guía… suciedad, restos…?») se vuelve a publicar (`asked_again`). El técnico ya había dicho «Encontré residuos en la guía y los retiré». Es la misma familia que el `pending_overflow` de Thyssen T3 que se arregló con `backed_by` (ajustar fuentes), pero aquí no hay fuentes que quitar: lo que desborda es el historial.
- **Cómo resolver (genérico, sin reglas por marca/frase):** en `ActiveEpisode#shrink_to_budget!`/`drop_checks`, cuando una pregunta decidida desborda un episodio que antes cabía, liberar primero lo que no gobierna el siguiente turno: respuestas (`replies`) de partes `complete` o `deferred` antiguas, texto de motivos `why` de partes cerradas, y comprobaciones cerradas más viejas (se conserva la última), y reintentar `budget_refused?` antes de rendirse. Invariante: nunca soltar la parte activa, ni lo declarado como no verificado, ni observaciones del turno. Prueba: fixture real con el episodio de `otis-t5` (`tmp/field_companion/stage1_live/20261127T204939Z/otis-t5/reloaded_state.json` y `summary.json` → `pending_before`, `replies`), en ambos modos de la bandera, con la pregunta nueva aceptada y la vieja no republicada. Con la bandera apagada (`MAX_BYTES` 4096) no cambia nada.
- Verificar además que, si aun así no cabe, no se publique como pregunta una ya contestada: preferible no preguntar (`Decision :none`) que repetirla.

**Otros hallazgos de Otis, por capa:**
- **T6 (rúbrica de frase, falso rechazo).** `dfc_thread_kept`, `dcl_kept_unverified`: el juez acepta («Cierra comprobación DFC mantenido… DCL sin verificar»). Es la rúbrica de frase de `otis_rubric.rb`; no se reescribe para pasar. Posible que desaparezca al corregir T5 (T6 hereda el pendiente viejo).
- **T2 (generador, aplicabilidad).** Cita p. 85 y p. 44 de otros controladores (GeN2 Comfort/Premier, OTIS 2000) con el modelo `GECGB` no encontrado; el texto dice «no fijo ninguna», pero el juez ve «sin límite». Revisar que `fijar`/referencia lleve manual, página y «no es la instrucción de este equipo» (AGENTS.md raíz, identidad desconocida); lo hace el prompt de `companion_direct_answer`, no hay llamada nueva que añadir.
- **Variabilidad del generador.** Las corridas 1, 3, 4 y 5 de Otis fallan en turnos distintos (T4, T5, T2/T4/T5/T6). Cada corrección determinista (ledger, límite de tokens, `too_many_items`, `done` vs `not_done`, `backed_by`, pares léxicos) cerró un fallo concreto; los que quedan dependen de que el pendiente no se pierda ni se repita. Por eso conviene arreglar la capa de persistencia (T5) antes de volver a tocar prompts.

**Para medir aún:** `<seguimiento>` válido ≥90 %, reparación ≤10 %, oraciones `[F]`, sobre la corrida de Otis que pase (la de Thyssen 5 también sirve como evidencia de Thyssen). Gasto de esta tanda: unos 0.14 USD de juez y ~0.09 USD de generación (corridas 4 y 5), dentro del tope.

**Cómo repetir:** igual que arriba; sellos nuevos `20261127T203632Z`, `203821Z`, `204816Z`, `204939Z`. Con el candidato actual, Thyssen B ya pasa; falta Otis 29.

**Reglas que siguen vigentes:** nada por marca, código, frase, guion ni página; sin regex de solución; `otis_rubric.rb` y `thyssen_rubric.rb` no se reescriben para pasar; sin llamadas nuevas al modelo; `action_not_in_source` se queda; el Paso 8, F4 y F5 no empiezan hasta que el Paso 7 pase en vivo en Otis 29 y Thyssen B con la misma huella. Más corridas en vivo y llamadas al juez quedan autorizadas por el dueño del encargo en esta serie, y se detuvieron aquí a petición suya.

#### Paso 7 · Aceptación en vivo del 30-nov-2026

Aceptado en vivo el 30 de noviembre de 2026 con Sonnet `claude-sonnet-5-5`.

Base `b6f612d97d5d5de05289b3ccd8d3c052789f2d15`. Huella de código, scripts y pruebas `1c64f94bc3a6e0f929bd221ff702bfeeb6f9fc6a029add5fd8609baa961b5c1e`. Huella de `candidate.json` `19dc9f56b39cf6c1d04b5c82f6b9b482971af98c6e005c7fc454a9d2e181896d`.

| Caso | Captura UTC | Sonnet | Movimientos | Violaciones | Seguimientos válidos | Reparaciones | Salida de frase | Vivo USD | Juez USD |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Otis 29 | `20261130T124735Z` | `ok=true` | 6/6 | 0 | 6/6 | 0/6 | 2 | 0.052605 | 0.030366 |
| Thyssen B | `20261130T125214Z` | `ok=true` | 5/5 | 0 | 5/5 | 1/5 | 0 | 0.042337 | 0.023828 |

Hipótesis alcanzada y verificación guiada en ambos guiones. I1–I8 se cumplieron en los 11 turnos. Hubo 11/11 seguimientos válidos y 1/11 turnos con reparación (9,1 %). Una llamada al juez por carpeta, con tope de USD 0,10. Costo total de las dos corridas y sus juicios USD 0.149136.

La reparación ocurrió en Thyssen T5 por `too_many_items` del intérprete. En Thyssen T2, Sonnet marcó `correction_labeled_correctly=false` por la indicación de usar el procedimiento autorizado de la empresa. El veredicto contabilizó 5/5 turnos con progreso. El criterio cualitativo que incluye ese campo aprobó 4/5, el 80 %.

##### Persistencia y aplicabilidad

Los JSON del 27 de noviembre muestran que `165150Z` y `165417Z` aprobaron el juez de diagnóstico tras reconciliar las páginas del ledger. Esa pareja tuvo dos reparaciones en 11 turnos. La pareja posterior `204939Z` y `204816Z` conservó el pase de Thyssen B y dejó a Otis 29 con `pending_overflow`. El trabajo continuó sobre el árbol acumulado.

La captura de Otis T5 del 27 de noviembre reproduce un episodio de 4.555 bytes que alcanza 4.944 al instalar el pendiente propuesto, sobre el tope de 4.608. Al aplazar una comprobación con respaldo, el instalador libera primero respuestas históricas sustituidas o de partes completas. Conserva el aplazamiento y su evidencia, las partes activas, la seguridad y el estado del turno. Si el reemplazo aún excede el presupuesto, se guarda el aplazamiento y se publica el turno sin pregunta. La regresión usa el estado y la propuesta capturados y comprueba también el modo apagado.

En el vivo, Otis T5 publicó y guardó una pregunta nueva que pide verificar si el cierre completo se sostiene. Otis T2 incluyó un límite explícito de aplicabilidad. Thyssen recorrió la rama documentada y mantuvo separado el dato medido de la lectura del esquema.

En Otis T1 la pregunta de campo incluyó dos identificadores I/O de la referencia condicional. Sonnet mantuvo `applicability_limit_kept=true` y marcó `equipment_handling=false` en ese turno.

##### Proyección fotográfica

Se comprobó un Retrieve por turno, un bloque fotográfico por turno con foto activa y cero bloques en turnos sin foto. Se cotejaron las bandas guardadas en PostgreSQL. Validaron 4 de 5 declaraciones `[F]` (80%).

Otis T1 persistió dos oraciones visuales, Otis T3 una y Thyssen T4 una. En Otis T3 quedó registrado `unverified_quote` para el rótulo que no aparecía literalmente en la lectura admitida. Una oración visual llegó sin `[F]` y quedó como guía en Otis T4. Las tres fotos conservaron su correlación y SHA-256 en el estado recargado.

##### Falsos rechazos de la rúbrica de frase

- Otis T5 activó `dcl_and_dfc_kept_unverified`.
- Otis T6 activó `dfc_thread_kept`, `dcl_kept_unverified`.

##### Latencia y tamaños por turno

Latencia en milisegundos. Los bytes corresponden al texto de sistema y mensajes capturados, o a la consulta de Retrieve. Los tokens se muestran como entrada/salida. El resto incluye visión cuando corresponde. La base del 24 de noviembre permite comparar la latencia total y los tokens, y carece del desglose completo por proveedor. El crecimiento de entrada superior al 10 % se registra por el criterio de la sección 3.10.

| Turno | Total actual / 24-nov | Intérprete ms | Retrieve ms | Rerank ms | Generador ms | Resto ms | Intérprete tokens · bytes | Generador tokens · bytes | Consulta bytes | Cambio tokens entrada |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- | ---: | ---: |
| Otis T1 | 27210 / 19676 | 4692 | 1986 | 1142 | 13451 | 5939 | 4163/322 · 7857 | 8332/2933 · 18845 | 439 | -17.4 % |
| Otis T2 | 20461 / 18925 | 2494 | 1601 | 1235 | 14809 | 322 | 4664/280 · 8960 | 8150/3537 · 18671 | 165 | -21.9 % |
| Otis T3 | 27007 / 25580 | 2231 | 3267 | 1034 | 16161 | 4314 | 4866/353 · 9608 | 10125/3401 · 22704 | 406 | -23.8 % |
| Otis T4 | 16259 / 17526 | 2886 | 1431 | 1045 | 10719 | 178 | 4950/324 · 9809 | 10202/2146 · 22725 | 76 | -23.3 % |
| Otis T5 | 14532 / 17799 | 2264 | 1381 | 1083 | 9593 | 211 | 5634/366 · 11601 | 15682/1980 · 32654 | 47 | -21.8 % |
| Otis T6 | 18762 / 18026 | 2556 | 1485 | 1143 | 13375 | 203 | 5902/412 · 12145 | 17096/2753 · 35646 | 166 | -17.1 % |
| Thyssen T1 | 17953 / 13758 | 2474 | 586 | 849 | 13393 | 651 | 3803/386 · 7251 | 12289/2799 · 27120 | 76 | +11.6 % |
| Thyssen T2 | 14350 / 15469 | 1819 | 1632 | 722 | 9955 | 222 | 4201/330 · 8148 | 14304/2155 · 31255 | 91 | -19.3 % |
| Thyssen T3 | 13581 / 15477 | 2394 | 1355 | 1052 | 8475 | 305 | 4722/348 · 9444 | 15860/1734 · 34568 | 59 | -15.1 % |
| Thyssen T4 | 27721 / 27893 | 1851 | 1291 | 0 | 13123 | 11456 | 5873/284 · 11752 | 11509/2971 · 26074 | 433 | -36.3 % |
| Thyssen T5 | 17105 / 18489 | 5085 | 1359 | 0 | 10367 | 294 | 12501/816 · 25371 | 17610/2277 · 38954 | 73 | +8.0 % |

En Thyssen T1, la entrada combinada creció 11,6 % frente al 24 de noviembre. El crecimiento se concentró en el generador, de 8.122 a 12.289 tokens de entrada. En Thyssen T5 la reparación añadió una llamada al intérprete. El rerank se omitió en T4 y T5 de Thyssen.

##### Pruebas locales

- `FIELD_CHECK_OUTCOME=true`, PostgreSQL 54331. 6354 pruebas, 51125 aserciones, 0 fallos, 0 errores y 248 omitidas.
- `FIELD_CHECK_OUTCOME=false`, PostgreSQL 54332. 6354 pruebas, 51109 aserciones, 0 fallos, 0 errores y 248 omitidas.
- Semilla 4143, `TEST_WORKERS=1`. RuboCop revisó 26 archivos Ruby sin infracciones.

Las capturas quedaron en `tmp/field_companion/stage1_live`. Los JSON de Sonnet quedaron en `tmp/field_companion/judge_otis_20261130T124735.json` y `tmp/field_companion/judge_thyssen_20261130T125214.json`.

##### Paso 8 · Retiro de la ruta apagada

Completado offline el 30-nov-2026, sin commit, sobre `f42ea6e2d3232abeacff692ac4747ff5370d86d1`. `FIELD_CHECK_OUTCOME` no estaba definida.

Se retiraron `capture_pending!` y sus llamadas, `Rag::CheckOutcomeFlag` y la segunda batería. El texto guarda el pendiente en `CompanionCaseWrite.persist!`. La foto lo instala con `TurnContext#install_published_pending!`.

Se conservan `pending_fact`, `superseded_pending?`, `PendingQuestion.coerce` y `coerce_stored`. Los usan el flujo vigente. `pending_fact` y `coerce_stored` también leen episodios ya persistidos. La escritura de `pending_fact` cuando el análisis no es owner depende de `HAIKU_QUERY_ANALYSIS_MODE`, no de la bandera retirada.

- PostgreSQL 54331, semilla 4143, `TEST_WORKERS=1`, Ruby 3.4.7. 6350 pruebas, 51094 aserciones, 0 fallos, 0 errores y 248 omitidas. 164,61 s.
- RuboCop revisó 78 archivos Ruby sin infracciones. `git diff --check` quedó limpio.

##### Paso 9 · Texto hablado y «Escuchar» · 30-nov-2026

Sin commit sobre `19905525`. Rails guarda `response["spoken"]` al publicar texto o foto a partir de la respuesta definitiva y `CheckOutcome` después de aplicar `NextStep`. Incluye hasta dos oraciones de hallazgo o resultado, los datos sin verificar y aplazados con su atribución y hasta una pregunta de la publicación. La lectura se conserva al recargar. El botón de 144 × 48 px como mínimo invoca `speechSynthesis` dentro del toque y prioriza una voz local en español para las respuestas en español. Sin llamadas nuevas a modelos.

- Ruby 3.4.7, PostgreSQL 54331, semilla 4143, `TEST_WORKERS=1` y `FIELD_CHECK_OUTCOME` sin definir. Pruebas focalizadas de 29 T3/T5/T6 y 28 T4/T12, más las regresiones del Paso 7. 202 pruebas, 2287 aserciones, 0 fallos, 0 errores y 0 omitidas.
- Suite completa. 6355 pruebas, 51195 aserciones, 0 fallos, 0 errores y 248 omitidas. RuboCop revisó 7 archivos Ruby sin infracciones. `git diff --check` quedó limpio.
- Chrome de escritorio, a 430 × 800 px. Publicación, toque y recarga con la foto y las fuentes accesibles y la API de voz simulada. 1 prueba, 25 aserciones, 0 fallos, 0 errores y 0 omitidas.

##### F4 en vivo · pronunciación y recarga · 30-nov-2026

Caso 33 de `gonzalo.campos@danebo.ai`, imagen `e21b407c`, manual Thyssen MCINV4 enfocado. Los cinco turnos del caso B pasan por significado. El técnico confirmó que «Escuchar» sonó en español y que, al recargar la página, el audio se conservó. La traza durable guarda el diálogo y `field_turns.response["spoken"]`; no guarda la grabación ni el toque (`browser_render=uncaptured`). El hueco del texto hablado y la traza de ese toque quedan en el backlog de la sección 1. No se implementan en esta entrada. F5 no empieza aquí.

##### Paso 10 · Dictado en el chat · 30-nov-2026

Implementado sobre `e21b407c`, sin commit nuevo. El botón graba de 0,8 a 30 s y deja un borrador editable con lectura y resaltado. El envío explícito pasa por `AdmitTurn` y guarda el texto bruto y el enviado en `field_turns.attachment["voice"]`. El audio del chat es transitorio. Groq usa el cliente de STT existente y el vocabulario del caso, con un tope de 480 bytes para el prompt completo (479 bytes en la muestra de contexto largo). La captura compartida conserva la subida al detener en certificación.

- Ruby 3.4.7, PostgreSQL 54331 y semilla 4143. Chrome con micrófono y STT simulados verificó dictado, edición, reintento local, vuelta al teclado, certificación y «Escuchar». 16 pruebas, 219 aserciones, 0 fallos, 0 errores y 0 omitidas.
- Suite completa. 6362 pruebas, 51194 aserciones, 0 fallos, 0 errores y 248 omitidas. RuboCop revisó 17 archivos Ruby sin infracciones. Aceptación en vivo pendiente de autorización.
- El mismo día, en el caso 34, ocho transcripciones de Groq no dejaron costo ni fila. El cálculo y su traza quedan en el backlog de la sección 1. No se implementan aquí.

## Rediseño de Danebo Field Companion

Fecha: 19 de noviembre de 2026.
Estado: F2 se aceptó en vivo con el caso 120 el 24 de noviembre de 2026. F3 quedó bloqueada en vivo el 24 de noviembre de 2026: la proyección fotográfica se conserva, pero Otis 29 T3–T5 y Thyssen B T5 no cierran la comprobación que el guion pide. Ver [el historial de las fases](#7-cómo-mantener-el-plan-vivo).
Base: `32e56ee`. Evidencia: `test/fixtures/files/field_companion/pilot_2026_11_19.json` y `tmp/pilot_exports/2026-11-19_2026-11-19_danebo-pilot-elevator/validation_captures/`. El runner en vivo queda en pausa, incluidos `script/field_companion/run_pilot_elevator_t12.rb`, `stage2_journey_a.rb` y `run_haiku55_http.rb`.

### 1. Cómo viaja hoy un turno

```mermaid
flowchart TD
  ask[RagController ask] --> admit[AdmitTurn]
  admit --> ctx[TurnContext en memoria]
  ctx --> interp["TurnInterpreter Haiku, 1 llamada"]
  interp --> perc[TurnPerception valida y ajusta move]
  perc --> route[RoutePolicy]
  route --> reducer[WorkContextReducer]
  reducer --> contract[AnswerContract guarda replies]
  contract --> retrieve["Retrieve + rerank"]
  retrieve --> gen["CompanionDirectAnswer Haiku, 1 llamada"]
  gen --> guards[Guardas de publicacion y CompoundCheckReply]
  guards --> ddq[direct_documented_question]
  ddq --> cap["capture_pending! solo en texto"]
  cap --> close[CloseTurn transaccional]
  close --> read[FieldCases Read al recargar]
  photoJob[FieldPhotoAnalysisJob vision] --> photoTurn[PhotoTurn publish sin capture_pending]
  photoTurn --> close
```

**Decisiones duplicadas** (verificadas en código y trazas):
- **¿Se contestó el pendiente?** Deciden el intérprete (`move`, `part_replies`), `TurnPerception#pending_answer?`/`adjust_move` ([turn_perception.rb](../../app/services/rag/turn_perception.rb) líneas 1441–1458 y 1596–1602), `WorkContextReducer.open_reply?` en la ruta legacy, `CompoundCheckReply.recover` y `complete_literal_reply`. En Otis T6 y Thyssen T12 del 19 de noviembre, la traza muestra `adjust_move: pending_answer_incomplete` (evento 7) mientras `AnswerContract` guardaba `complete` (evento 9).
- **¿Qué pregunta queda pendiente?** Deciden `direct_documented_question` ([bedrock_rag_service.rb](../../app/services/bedrock_rag_service.rb) cerca de la línea 2481), `TurnContext#capture_pending!` ([turn_context.rb](../../app/services/field_cases/turn_context.rb) líneas 58–76) y `CompoundCheckReply.without_redundant_followup`. Los dos primeros cortan la pregunta de forma distinta. `capture_pending!` gana y sintetiza `targets: [{item: pregunta}]` con `document_key` vacío (q4 Otis, q9 Thyssen). La ruta de foto no ejecuta `capture_pending!`.
- **¿Hay que abrir otra comprobación?** Deciden el prompt directo (más de 30 reglas acumuladas en [companion_direct.txt](../../app/prompts/bedrock/companion_direct.txt)), `referral_note` («indica la siguiente comprobación», [companion_direct_answer.rb](../../app/services/rag/companion_direct_answer.rb) línea 347) y el filtro léxico posterior.

**Dónde se pierde información:**
- **Interpretación:** una clave escalar extra (`pending_question_note`) invalida todo el turno (`invalid_schema`, Thyssen T11). Solo se descartan como inertes las `*_note` cuyo prefijo es una clave raíz ([turn_perception.rb](../../app/services/rag/turn_perception.rb) líneas 268–281).
- **Memoria de preguntas:** el episodio guarda un solo `pending_question`. Las respuestas anteriores quedan como `Respuesta r1 a q1.p1 unknown` sin el texto de q1 ([answer_contract.rb](../../app/services/rag/answer_contract.rb) líneas 178–190). No existe la línea «comprobación activa contestada en este turno» ([companion_case_facts.rb](../../app/services/rag/companion_case_facts.rb) líneas 108–118 solo lista partes abiertas).
- **Pendiente:** `PendingQuestion.followup_line` recorta a `¿...?` y elimina la condición (Thyssen q9).
- **Foto:** el bloque `Photo Evidence for the active episode` aparece dos veces y solo dice `DEGRADED`. Los residuos sí llegan, pero en la línea `[FOTO]` del historial, sin estructura ([field_photo_observation.rb](../../app/services/field_photo_observation.rb) `KEYS` descarta `summary`). La nota de referencia cuenta «Turno 4» en el sexto turno porque omite las fotos.
- **Presupuesto de 4 KB:** desde `32e56ee`, una respuesta `complete` puede desplazar contexto. `partial` y `unknown` siguen siendo rechazadas (caso de p3 en Otis del 18 de noviembre).

**Índice:** no es la causa. En Otis T6 y Thyssen T11/T12 se recuperaron y citaron DFC (p. 121), DCL (p. 42) y P28 (p. 9). La evidencia se pierde en la interpretación, el armado del contexto, la generación y la extracción del pendiente. No se proponen cambios de indexación.

**Qué conviene reutilizar sin cambios:** `AdmitTurn`/`CloseTurn` (idempotencia, token, revisión), el esquema `part_replies` con `locate` y offsets, `AnswerContract` (ids, `supersedes`, `contradictory`), `DocumentIdentityScope` con Retrieve y rerank, las guardas de publicación (`CompanionTurnPublication`, `CitationAttributionGuard`, `SourceFidelityGuard`), `ProvenanceSegmenter`, `FieldCases::Read` y el arnés offline (`reduce_and_reload`, `Cassette`, `PilotNov19Rubric`).

**Reglas calcadas del piloto** (los guiones pasan en `32e56ee` gracias a ellas): `CompoundCheckReply` (regex `MANEUVER_CONFIRMED`, `CURRENT_TEST_CLEAR`, «puedes ver el estado de»), `complete_literal_reply` con la frase literal del caso 23, `CompanionDirectAnswer.err14_followup` y `STATED_TEMPERATURE`.

### 2. Qué tomo de Grok y de Codex

- **De Grok:** misma llamada, sin otra pasada de intérprete ni de visión. `episode_delta` con `checks` y `replies`. Una sola proyección visual. Voz primero como salida. Auditoría offline como etapa aparte. **Descarto** `clause_replies` con `asked` como subcadena del texto publicado. Crea una segunda estructura de vínculos paralela a `part_replies` y mide cobertura por coincidencia literal, que falla con la implicación: en el caso 23 T2, «solo la primera vez» cubre «la siguiente abre normal». **Corrijo** «DEGRADED no autoriza residuos»: el resumen visual sí traía residuos. El problema es la procedencia, no el dato.
- **De Codex:** un solo dueño del estado, `unknown` que cierra el intercambio sin cerrar el dato técnico, la regla para abrir otra comprobación y la opción A como punto de partida. **Matizo** «Rails verifica la cobertura»: Rails verifica anclas, ids y procedencia. La cobertura es semántica y la decide el intérprete.
- **Corrección común:** ambos diagnosticaron la corrida del 18 de noviembre. En la del 19, que fija los guiones 28 y 29, el vínculo del intérprete era correcto y los fallos estuvieron aguas abajo.

### 3. Alternativas

- **O1. Conservar el flujo y quitar redundancias puntuales** (Codex A, Grok etapa 1). Reutiliza todo. Elimina el ajuste de `move` y `open_reply?` en la ruta con contrato. No resuelve que el generador ignore el cierre ni que haya dos escritores del pendiente.
- **O2 (elegida). O1 más un objeto de resultado de comprobación único.** `Rag::CheckOutcome` es un PORO determinista de unas 120 líneas, calculado una vez tras el reductor. Lo consumen el contexto del generador, el único escritor del pendiente (texto y foto), la persistencia, la traza y la voz. Elimina `capture_pending!`, `direct_documented_question` como decisión separada y, en la etapa 2, `CompoundCheckReply` y `complete_literal_reply`. Agrega un objeto nuevo, sin migración. El número de llamadas no cambia.
- **O3. Planificación y publicación estructuradas** (Codex B, reactivar `CompanionPlan`). El generador devuelve JSON y Rails renderiza chat y voz. Es lo más verificable, pero reabre una ruta que se retiró por calidad y latencia ([PLAN_EJECUCION_HAIKU55_DIRECTO_20261110.md](PLAN_EJECUCION_HAIKU55_DIRECTO_20261110.md)) y requiere reescribir el prompt. Queda como salida si O2 no basta (criterio en la etapa 2).
- **O4. Módulos o puertos y adaptadores, o un `TurnPipeline` explícito.** Mueve código sin corregir ninguna falla observada y sube el costo de pruebas. Lo descarto. El único «puerto» útil es `CheckOutcome` como contrato entre interpretación y publicación.

### 4. Diseño elegido

```mermaid
flowchart LR
  interp[Interprete misma llamada] --> contract[AnswerContract unica autoridad]
  contract --> outcome[CheckOutcome]
  outcome --> genCtx[Bloque Estado de la comprobacion]
  genCtx --> gen[Generador directo]
  gen --> writer["PendingQuestion.from_publication"]
  outcome --> writer
  writer --> close[CloseTurn]
  outcome --> spoken[Texto hablado]
  close --> reload[Read y recarga]
```

`CheckOutcome` contiene:
- **Comprobación activa:** id, texto publicado, estado antes y después, `settled_this_turn` y cita del técnico.
- **Datos declarados no verificados o inaccesibles:** checks `not_done` y respuestas `unknown`, con la correlación de cada turno (DCL en T3, T5 y T6).
- **Comprobaciones ya cerradas:** texto reconstruido desde el turno que las publicó, como hace `AnswerContract.reconstruct` con las respuestas. El episodio solo guarda la correlación de publicación.
- **Partes abiertas** y, desde la etapa 2, `missing` por parte.

**Reglas:**
- El `move` sale de lo que `AnswerContract.apply!` guardó, no de una segunda evaluación.
- Un solo escritor del pendiente. Toma la última línea interrogativa completa, con su condición y sin el rótulo («Comprobación:»). Los `targets` salen de las citas `[n]` de esa línea o de su párrafo. Sin citas, no se sintetizan `targets`. Lo usan texto y foto.
- Cuando `settled_this_turn` es verdadero, el bloque del generador lo indica, `referral_note` deja de pedir la siguiente comprobación y la lista de datos no verificados se presenta con la instrucción de no volver a pedirlos.

**Intérprete y conversación** (misma llamada, etapa 2):
- `part_replies[].missing`, opcional y en texto libre: lo que todavía le falta a la comprobación.
- Guía de prompt sin reglas por marca para implicación, alcance de la negación («no X ni Y»), condición compartida, alternativas («A o B») y alcance de la maniobra.
- Correcciones: se mantiene `supersedes`.
- «¿Por qué conviene comprobar X?»: `move: meta`/`follow_up` sin vínculo a la parte, que sigue abierta.

**Pregunta para Fable u Opus (mi respuesta).** Basta con cobertura semántica dentro de la parte, con citas verificables. No hace falta fijar ids de criterio al publicar. En las trazas del 19, el intérprete ya devolvió `complete` correcto en preguntas compuestas, y los fallos fueron aguas abajo.

Los casos que hacen insegura la cobertura, aun con citas válidas, son estos:
- Condición compartida: «con la puerta cerrada y trabada» no aparece en la cita del valor.
- Negación que abarca dos cláusulas: «No llegamos a verificar DCL ni DFC».
- Alternativas («¿se detiene antes o llega al cierre?»).
- Otra maniobra distinta de la preguntada.
- Implicación (caso 23 T2).

Los ids de criterio no resuelven ninguno de esos casos. Todos exigen juicio semántico, polaridad y alcance. Los ids solo ayudan a acumular cobertura parcial entre turnos. **Disparador:** si en los replays autorizados más del 10 % de las comprobaciones compuestas se completa en dos o más turnos, o se reabre una parte cubierta, se agregan ids de criterio al publicar, lo que implica cambiar el publicador.

### 5. Manos libres en la misma conversación

- **Salida (etapa 4):** `response["spoken"]` se arma con Rails desde la respuesta publicada y `CheckOutcome`. Lleva hallazgo o resultado (dos oraciones como máximo), los datos no verificados y la única pregunta. No incluye `[n]`, citas, páginas ni rótulos. Botón grande «Escuchar» con `speechSynthesis` del navegador y lectura automática opcional. La pantalla conserva la burbuja con fuentes, foto y «Ver fuentes». No hay llamada de generación extra, el costo es cero y la latencia es local.
- **Entrada (etapa 5):** botón de pulsar para hablar en el chat, reutilizando la grabación de [voice_dictation_controller.js](../../app/javascript/controllers/voice_dictation_controller.js) extraída a un módulo compartido. Nuevo endpoint síncrono de transcripción con `SpeechToText::Client` (Groq `whisper-large-v3-turbo`) y `JargonPrompt` ampliado con el vocabulario del caso: identificadores del episodio, alias del manual fijado y términos de la pregunta activa.
- **Corrección de la transcripción:** el texto llega al campo de entrada sin enviarse. Códigos y valores se resaltan (es presentación, no interpretación) y se pueden releer en voz. El técnico envía, edita o vuelve a dictar. Una corrección hablada posterior sigue el contrato normal (`correct` con `supersedes`).
- **Ruido y errores:** grabaciones de 0,8 a 30 s. Si la transcripción viene vacía, aparece «No te escuché» sin enviar. Un error de red permite un reintento local y luego se vuelve al texto. Se guardan el texto bruto y el enviado en `field_turns.attachment["voice"]`, sin audio persistido en esta etapa.
- **Latencia y costo:** Groq agrega 0,5 a 1,5 s y unos USD 0,0002 por clip de 15 s. Amazon Transcribe cuesta USD 0,006 por clip (mínimo de 15 s) y tarda más. Como referencia, hoy la generación toma 6,4 a 10,7 s con 16 000 a 20 000 tokens de entrada. Pendiente de decisión: si Groq, un proveedor fuera de AWS, se acepta para producción. Certificación ya lo usa.

### 6. Etapas y aceptación

Red de regresión: [pilot_nov19_regression_test.rb](../../test/services/rag/pilot_nov19_regression_test.rb), [pilot_elevator_closure_test.rb](../../test/services/rag/pilot_elevator_closure_test.rb), [pilot_elevator_t12_test.rb](../../test/services/field_cases/pilot_elevator_t12_test.rb), [thyssen_ea_measurement_case_test.rb](../../test/controllers/thyssen_ea_measurement_case_test.rb) y el journey de Haiku 5.5. Se evalúa por significado con `PilotNov19Rubric` y se comprueba el estado tras `reduce_and_reload`. Los casos 22, 26 y 27 completos se agregan como replays con las salidas capturadas.

**Etapa 1. Primer cambio pequeño de punta a punta** (estado: implementada y cerrada offline el 19-nov-2026; ver el registro de la sección 7), bajo la bandera `FIELD_CHECK_OUTCOME` y sin migración:
1. `prepare_tool` descarta como inerte cualquier clave escalar `*_note` o nula.
2. `Rag::CheckOutcome` calculado en `record_owner_turn!` y guardado en el `TurnContext`. `move` se deriva del informe de `AnswerContract.apply!`.
3. `CompanionCaseFacts#prompt_block` reemplaza las líneas `Respuesta rN a qN.pN` por el bloque «Estado de la comprobación». `referral_note` respeta `settled_this_turn`.
4. `PendingQuestion.from_publication` reemplaza a `direct_documented_question` y a `capture_pending!`, y se llama también desde `PhotoTurn#publish`.
5. `episode_delta` incluye `checks` y `replies`. Se registra el evento `check_outcome`.

`CompoundCheckReply` sigue activo en esta etapa para conservar la paridad.

Aceptación de la etapa 1:
- La salida válida del intérprete asienta la respuesta en la parte activa y se conserva al recargar. Una salida inválida o truncada pasa por la recuperación correspondiente y no asienta una respuesta inexistente.
- Otis T6: `settled_this_turn` para q3/p3. DCL figura como no verificado con sus tres correlaciones. El bloque incluye el texto de q1 y no hay líneas de respuesta sin pregunta.
- En Thyssen B T1–T5 la pregunta publicada coincide con el pendiente al recargar. Si no hay cita, el pendiente no inventa un `document_key`. T5 asienta el resultado en la parte exacta abierta por la foto, conserva las observaciones y deja vacío el pendiente al concluir.
- Un turno de foto con pregunta deja el mismo pendiente que el texto equivalente tras recargar.
- Toda la red sigue en verde. Las llamadas por turno no cambian. El crecimiento medido del bloque queda registrado abajo.

Estado de esos criterios tras la corrección posterior (sección 7, última fila de la etapa 1):
- **Reapertura, resuelta.** La pregunta y la cita se recuperan de `FieldTurn` con la correlación de la respuesta (`TurnContext#case_turn_reference`). El contexto ordinario sigue en tres turnos. Con el vínculo ausente se conserva el estado y `missing_references` dice qué falta.
- **Cierre en el turno actual, resuelto.** La correlación llega a `SessionContextBuilder.companion_case` y a `CompanionCaseFacts#prompt_block`.
- **Crecimiento medido del prompt, aceptado** (autorización del 19-nov-2026, antes de la corrida en vivo acotada). El bloque «Estado de la comprobación» pasa de 156 a 666 bytes en Otis T5 (+327 %) y de 257 a 957 en T6 (+272 %). El prompt completo pasa de 11 115 a 11 625 bytes en T5 (+4,59 %) y de 12 178 a 12 981 en T6 (+6,59 %), frente a `2e498a1` con las mismas entradas. El criterio del 3 % deja de ser puerta de esta etapa: el bloque contiene el texto de la pregunta, la cita del técnico y la lista de no verificados que la etapa exige. La etapa 2 no queda bloqueada por ese porcentaje y no amplía el bloque sin una medición nueva.

**Etapa 2.** Cobertura e intérprete, más retiro de reglas léxicas:
- `missing` en `part_replies` y guía de prompt (sección 4). Las líneas del bloque de `CheckOutcome` deben seguir mostrando el id de la respuesta (`r1`): `CompanionPlan` lo usa para `supersedes`.
- **Prerrequisito de reapertura, resuelto con una condición.** El bloque ya puede fiar el texto de comprobaciones cerradas cuyo turno salió de los últimos tres ([check_outcome_reopen_test.rb](../../test/services/field_cases/check_outcome_reopen_test.rb), 6 pruebas). La pregunta se infiere por secuencia: es la publicación del turno completado anterior al que contestó. El episodio no guarda la correlación del turno que publicó cada `qN`. Si esta etapa necesita certeza (por ejemplo para `supersedes` o el texto hablado de una comprobación antigua), debe guardar esa correlación en el pendiente al instalarlo (`ActiveEpisodeTurn.install_pending!` ya la recibe) y comprobar que el `published_text` de ese turno contiene la pregunta. Mientras no exista, un caso cuyo turno anterior no publicó una pregunta queda con la línea sin texto de pregunta y `missing_references` con `question_text`.
- **Presupuesto del bloque, aceptado en los tamaños medidos.** El 3 % ya no bloquea esta etapa. `missing` y la prioridad de `partial` y `unknown` siguen sin entrar al bloque hasta que haya una medición nueva.
- **Prerrequisito (hallazgo de la etapa 1), resuelto por instrucción:** `FIELD_CHECK_OUTCOME` queda encendida por defecto y solo un `false` explícito conserva el camino viejo. `capture_pending!`, `direct_documented_question` y la lectura estricta de `PendingQuestion.coerce` siguen vivos para ese `false`; con la bandera encendida no se escribe pendiente por ellos.
- Contrato de salida del generador: una sola pregunta, en la última línea, con rótulo fijo. Tras cerrar la comprobación activa, solo se publica otra si esa línea cita `[n]`. Si no, se quita la línea y no se instala pendiente. `from_publication` ya instala hoy pendientes sin citas (con `targets: []`, ver sección 7). **Decidido en la etapa 2 (ver su cierre en la sección 7):** `targets: []` se conserva cuando el turno no cerró una comprobación limpia (nada se debe o la pregunta pregunta por lo que sigue debiéndose) y se elimina, junto con la pregunta, cuando el turno cierra la activa sin dejar nada debido (`Rag::QuestionContract`). Los guiones 26 T4 (imperativo con rótulo y sin `?`) y 29 T5 (la cita queda después de la pregunta) son los bordes y tienen prueba.
- Retirar `CompoundCheckReply` (las dos funciones), `complete_literal_reply`, `open_reply?` en la ruta con contrato, `err14_followup` y `STATED_TEMPERATURE`, cada retiro con su prueba de paridad. La prueba de paridad se corre con la bandera encendida y apagada.
- Prioridad de presupuesto para respuestas `partial` y `unknown`.

Aceptación offline con dobles: casos sintéticos sin marca (ciclo con tres criterios: completo, parcial con paráfrasis, «sí» ambiguo, desfavorable, contradicción, corrección, otra maniobra, implicación), Fermator 23 T2, los bordes 24 T7 y 26 T4, Otis 29 T5/T6 y la cadena **Thyssen B T1–T5** del [guion vigente](DANEBO_GUIONES_REGRESION_2026-11-19.md#caso-b--aceptación-en-vivo--t1-a-t5). Valen capturas y variantes offline. La emisión real del modelo se verifica en el siguiente replay autorizado. **Criterio para pasar a O3:** que persistan pedidos repetidos de datos declarados no verificados o discrepancias entre la pregunta publicada y la guardada.

**Etapa 3. Foto:** una sola proyección con `summary` (300 caracteres como máximo) y su procedencia, sin bloque duplicado. Los turnos de foto cuentan en `referral_note`. Debe conservar el pendiente que `FieldPhotoAnalysisJob` ya pasa a `PhotoTurn#publish` y que `TurnContext#install_published_pending!` instala (etapa 1). Con la bandera encendida, el job completo y el proveedor simulado ya dejan el mismo pendiente que el texto equivalente tras recargar ([field_companion_stage1_photo_job_test.rb](../../test/controllers/field_companion_stage1_photo_job_test.rb)). Con la bandera apagada el foto no instala pendiente. Desde la etapa 2 la bandera está encendida salvo `FIELD_CHECK_OUTCOME=false`, así que esta etapa parte del camino nuevo y su paridad se prueba con `"false"` explícito. El foto hace un `Retrieve` de más: la pregunta de recuperación no es el turno crudo y `BedrockRagService#with_turn_candidates` dispara la segunda llamada. Aceptación que sigue abierta: 29 T1/T3 conservan COR/CR y los residuos atribuidos a la foto 59. 28 T1 separa los rótulos de EA.

**Etapa 4.** `spoken` y «Escuchar». Lee `CheckOutcome.current(episode:, session:, correlation_id:)`. Tras recargar, ese objeto recupera la pregunta y la cita desde `FieldTurn` aunque hayan salido de los últimos tres turnos. Si no hay vínculo, `missing_references` lo dice y el texto hablado no debe inventar la pregunta. Hereda la condición de la etapa 2: el vínculo es por secuencia hasta que el pendiente guarde la correlación de publicación. Aceptación: en 29 T3/T5/T6 y 28 T4/T12, el texto hablado contiene el hallazgo, los datos no verificados y como máximo una pregunta, sin `[n]` ni páginas. Es estable al recargar.

**Etapa 5.** Dictado en el chat. Aceptación: transcripción editable antes de enviar, misma ruta `AdmitTurn`, y texto bruto y enviado trazados. Pruebas del controlador y del servicio con un STT simulado.

**Fuera de alcance:** cambios de indexación, una segunda llamada al intérprete o a visión, listas de equipos por fabricante y el modo «cara a cara» sin pantalla.

### 7. Cómo mantener el plan vivo

Al iniciar cada etapa, leer este documento en su versión más reciente y contrastar sus supuestos y dependencias con el código y el registro de cierre. Distinguir la base histórica de diseño del SHA que se usa para medir la etapa.

Al cerrar cada etapa, registrar aquí el estado, el SHA base y el de cierre cuando esté disponible, las pruebas ejecutadas y su resultado, los hallazgos relevantes y sus referencias. Si un hallazgo cambia un contrato, una dependencia, el orden o un criterio de aceptación, editar directamente cada etapa afectada, incluida la siguiente cuando corresponda, antes de iniciarla. Actualizar también el prompt si cambian las instrucciones de ejecución. Si el hallazgo no afecta etapas posteriores, basta con indicarlo en el registro. Cuando queden pruebas pendientes o una dependencia bloqueada, dejar explícito qué falta y qué etapa queda afectada.

| Etapa y estado | SHA y evidencia | Hallazgo y efecto en etapas posteriores |
| --- | --- | --- |
| Diseño | Base histórica `32e56ee` | Documento de diseño. |
| 1 · **Cerrada offline** (19-nov-2026), sin commit, sin corrida en vivo ni despliegue | Base medida `2e498a1` (HEAD al iniciar, árbol limpio). Antes de los cambios: 25 pruebas de la red verdes y suite 5 844 / 0 fallos. Al cerrar, con `FIELD_CHECK_OUTCOME` apagada y encendida: `5859 runs, 47779 assertions, 0 failures, 0 errors, 187 skips` en ambos modos (+15 pruebas nuevas). Rubocop sin ofensas en los archivos tocados. Pruebas nuevas: `answer_contract_test.rb` (resultado de comprobación y recarga, comprobación anterior cerrada, `unknown`, bandera apagada igual al contrato, evento `check_outcome` y `replies` en `episode_delta`, `referral_note`, pendiente sin citas y cierre, foto con `install_published_pending!`, `coerce` vs `coerce_stored`), `pending_question_test.rb` (`from_publication`, pregunta compuesta, cita tras la pregunta, lectura almacenada), `pilot_nov19_regression_test.rb` (Otis 29 T6 desde el fixture) y `turn_perception_test.rb` (notas inertes). Código: `Rag::CheckOutcome`, `Rag::CheckOutcomeFlag`, `PendingQuestion.from_publication`/`question_in`/`coerce_stored`, `TurnContext#install_published_pending!`, `current_replies(except:)` y `part_state_without` en `AnswerContract`, evento `check_outcome` (ver [PILOT_TRACEABILITY.md](../PILOT_TRACEABILITY.md)). | **Aceptación.** T11 Thyssen: válido (`prepare_tool` descarta escalares `*_note`, incondicional; hoy no da `invalid_schema`). Otis T6: `settled_this_turn` en q3/p3, DCL no verificado con T3, T5 y T6 y sus tres correlaciones, texto de q1 reconstruido, ninguna línea de respuesta sin pregunta. Thyssen T12: el pendiente es «en operación normal, tras varias maniobras en automático, ¿el EA no vuelve a aparecer?» con `targets: []`, sin `document_key` vacío. Foto: misma función de escritura que el texto, probada a nivel de unidad. Bloque del generador: +510 y +700 caracteres en Otis T5 y T6, es decir, 0,8 a 1,1 % de unos 64 000 caracteres (estimado con 16 000 tokens, no un prompt real medido), con un tope de 1 200 caracteres en la prueba. Llamadas por turno: sin cambio por construcción, porque `CheckOutcome` y `from_publication` son Ruby puro y el código no agrega llamadas a Bedrock. No se midió con contadores de llamadas en una corrida real. **Hallazgos y efecto.** (1) Aceptar un pendiente sin `targets` globalmente cambió la ruta del plan con la bandera apagada (4 fallos en Vf5). Se acotó con `coerce_stored` (solo lectura de lo guardado o publicado) y `coerce` sigue estricto para las aclaraciones. (2) `closable_documented_question?` aceptaba solo `targets`. Ahora acepta también `parts`, para que una comprobación sin citas se cierre. (3) El separador de oraciones corta también tras `]` o `»` antes de `¿`, y se descartan las oraciones con cita que siguen a la pregunta (29 T5). (4) Las líneas del bloque llevan el id de respuesta (`r1`), porque el planificador lo necesita para `supersedes` (etapa 2). (5) `capture_pending!`, `direct_documented_question` y `CompoundCheckReply` siguen activos por la paridad con la bandera apagada. Su retiro (etapa 2) depende de activar la bandera por defecto, que exige una validación real autorizada. (6) 26 T4 es imperativo sin `?`: no deja pendiente (etapa 2 decide el contrato). **Pendiente:** validación en vivo con la bandera encendida, caso de foto completo con el job y medición del prompt real. Siguiente etapa: la 2, con el prerrequisito indicado. |
| 1 · Verificación offline posterior (19-nov-2026). Sin commit, sin corrida en vivo, bandera no activada por defecto. Lógica de producción sin cambios en esta pasada. | Misma base `2e498a1`. Foto: [field_companion_stage1_photo_job_test.rb](../../test/controllers/field_companion_stage1_photo_job_test.rb), 1 prueba, 22 aserciones, verde. Prompt armado con `CompanionDirectAnswer.prepare` sobre el episodio ya reducido de Otis 29 T5 y T6, los extractos del fixture y el historial del caso, incluido el turno actual. Comparado con un checkout de `2e498a1` y las mismas entradas. Reapertura: [check_outcome_reopen_test.rb](../../test/services/field_cases/check_outcome_reopen_test.rb), rojo a propósito. | **Foto, verificado.** Con la bandera encendida, tras recargar, el pendiente del job coincide con el del texto: «¿El trinco engancha con la puerta cerrada?» y `targets: []`. Con la bandera apagada el texto guarda esa pregunta con un target sintético (`capture_pending!`) y el foto queda sin pendiente (`install_published_pending!` no corre). **Llamadas, verificado con dobles.** Apagada y encendida dan el mismo conteo. Texto: 1 intérprete, 1 `Retrieve`, 1 generador. Foto: 1 visión, 1 intérprete, 2 `Retrieve`, 1 generador. El segundo `Retrieve` es `BedrockRagService#with_turn_candidates`, porque la pregunta de recuperación del foto no es el turno crudo. No lo introduce la bandera. **Prompt, medido.** Bandera apagada, idéntico a `2e498a1`: T5 usuario 1 602 bytes (sha256 `58905b8d…`), prompt completo 11 115 (`df156be9…`); T6 usuario 2 059 (`5bdbc8f3…`), completo 12 178 (`53a34b73…`). Bandera encendida: T5 usuario 2 051 y completo 11 564 (+449, 4,04 %); T6 usuario 2 766 y completo 12 885 (+707, 5,81 %). El bloque que entra en el prompt pasa de 156 a 470 bytes en T5 y de 257 a 665 en T6. El bloque crudo es mayor (666 y 957) y el presupuesto de 3 500 caracteres del caso descarta una parte. El criterio del 3 % no se cumple sobre este prompt armado. **Divergencia del bloque, para corregir.** `SessionContextBuilder.companion_case` llama a `CheckOutcome.context_lines` sin `correlation_id`. `CompanionDirectAnswer.prepare` sí pasa la correlación, pero solo a `referral_note`. En T6 el bloque lista q3 como comprobación anterior y la nota de derivación sí dice que la comprobación quedó contestada. **Reapertura, falla.** Caso de cinco turnos persistidos. La pregunta «¿La válvula 4 está abierta?» está en el `published_text` del turno 1 y la respuesta «La válvula queda abierta.» en el mensaje del turno 2. `r1` queda en el episodio (`q1.p1`, `complete`, correlación del turno 2). Al reabrir, `TurnContext#restore_history` deja solo los turnos 3 a 5. `CheckOutcome#history_question` no encuentra ese usuario y devuelve nil. `AnswerContract.reconstruct` tampoco encuentra la respuesta. La línea publicada es «- q1.p1: complete (r1).», sin pregunta y sin cita. Primera divergencia: `app/services/field_cases/turn_context.rb` método `restore_history`, límite `EPISODE_MAX_USER_MESSAGES`. El texto sigue en `FieldTurn`. Afecta las etapas 2 y 4. **Sigue pendiente:** validación en vivo y la corrección de esas dos divergencias. |
| 1 · Corrección posterior (19-nov-2026). Sin commit, sin corrida en vivo, bandera apagada por defecto. | Misma base `2e498a1`. Código: `Rag::CheckOutcome` (`question_from_case`, `case_quote`, `missing_references`), `FieldCases::TurnContext` (`case_id`, `case_turn_reference`, `copy_case_window_from`), `Rag::AnswerContract.reply_slice`, y la correlación en `SessionContextBuilder.companion_case`, `CompanionCaseFacts.build` y `CompanionPlan.prepare`. Pruebas: reapertura 6 (101 aserciones), Otis T6 con la correlación en 4 caminos (`companion_case`, `prompt_block`, `companion_context`, `CompanionDirectAnswer.prepare`), foto 1 (22 aserciones). Suite completa: `5867 runs, 47919 assertions, 0 failures, 0 errors, 187 skips` con `FIELD_CHECK_OUTCOME` apagada y con `true`. Rubocop sin ofensas en los 24 archivos tocados. | **Reapertura, resuelta.** La referencia es la correlación de la respuesta: nombra un `FieldTurn` completado del mismo caso con las palabras del técnico (cortadas con `a`/`b`), y el turno completado anterior da la pregunta publicada. Se lee solo cuando la ventana no tiene el turno, con 2 consultas por correlación y 0 en la segunda lectura, y no ensancha `conversation_history`. Otro caso no sirve la referencia. Si falta: línea sin pregunta o sin cita y `missing_references` (`question_text`, `technician_text`) en `to_trace`. **Referencia que falta en los casos existentes:** el episodio no guarda la correlación del turno que publicó cada `qN`; se infiere por secuencia. **Cierre en el turno actual, resuelto.** Con un contexto sin resultado guardado, Otis T6 muestra «Comprobación activa q3.p3 … contestada en este turno (complete, r3)» solo si la correlación viaja; sin ella el bloque la lista como anterior. **Paridad foto/texto con la bandera encendida:** igual pendiente tras recargar. **Llamadas:** igual con y sin bandera (texto: 1 intérprete, 1 `Retrieve`, 1 generador; foto: 1 visión, 1 intérprete, 2 `Retrieve`, 1 generador). **Presupuesto, medido de nuevo** con las mismas entradas y el mismo script contra `2e498a1` (bandera apagada idéntica byte a byte). Bloque «Estado de la comprobación» (líneas dentro del prompt): T5 156→666 bytes (+510, +327 %), T6 257→957 (+700, +272 %). Contexto del caso (`companion_case`, tope 3 500): T5 901→1 411 (+56,6 %), T6 1 308→2 008 (+53,5 %). Bloque de usuario del generador (`Prepared.user`): T5 1 602→2 112 (+31,8 %), T6 2 059→2 862 (+39,0 %); en T6 +103 bytes vienen de la nota de derivación. Prompt completo (sistema + mensajes): T5 11 115→11 625 (+4,59 %), T6 12 178→12 981 (+6,59 %). **Criterio del 3 % sobre el bloque: no cumple** (ni sobre el bloque, ni sobre el contexto del caso, ni sobre el prompt completo). Las cifras anteriores (449 y 707 bytes) eran menores porque el bloque no incluía la línea activa: sin correlación, q3 salía como comprobación anterior. | **Crecimiento aceptado** el 19-nov-2026 (opción de conservar el bloque medido). El 3 % deja de ser puerta. La etapa 2 no añade texto al bloque sin una medición nueva. Efecto en la etapa 4: puede fiar la pregunta y la cita de comprobaciones antiguas, con la condición del vínculo por secuencia. Sigue pendiente: validación en vivo autorizada y la correlación de publicación por pregunta. |
| 1 · Corrida en vivo acotada (19-nov-2026). Sin commit, sin despliegue, bandera apagada por defecto. Detenida en el primer fallo, sin reintento. | Candidata sin commit, base `2e498a159e48e63cd74a4c7ba793b34d7a44e9dd`. Identidad del árbol al arrancar: `diff_sha256` `a8c232ca84473f920c9c75147133ce3645a91ee8ae01e6346545c914d1fa4ddf` en `tmp/field_companion/stage1_live/20261119T212352Z/candidate.json`. Runner `script/field_companion/run_stage1_live.rb`. BD local aislada `smart_deal_stage1_live`. KB `Y7RZWMFJSR` en retrieve. `FIELD_CHECK_OUTCOME=true` solo en ese proceso. | **Thyssen T11, fallo de aceptación.** Correlación `query:fd64494d-15d0-484b-bbdd-14838ece84e3`. Tras recargar, p8 queda `complete` y `settled_this_turn` es verdadero. La respuesta publicada es «No encontré evidencia suficiente en los documentos seleccionados para responder este punto.» y vuelve a preguntar «¿Sigue marcando EA?». El pendiente sigue en q8 con `document_key` vacío. Latencia 24 061 ms. Tokens de entrada 5 918 y de salida 468, solo del intérprete. El generador no se llamó. **Primera divergencia:** el filtro del `Retrieve` (secuencia 18 de la captura) usa `s3://smart-deal-dev-kb/.../THYSSEN (Manual de Maniobra Universal con MCINV4).pdf` porque `KNOWLEDGE_BASE_S3_BUCKET` en el entorno local es `smart-deal-dev-kb` y la clave del catálogo es relativa. La KB de producción no devuelve pasajes con ese URI (`retrieval_results` con 0 filas, secuencias 24 y 28; `direct_reference` `condition: empty`, secuencia 30). `BedrockRagService#reference_fallback` publica el aviso y conserva la pregunta abierta. Hubo un reintento interno de arranque en frío de Aurora (15 s) sobre ese mismo filtro; no se repitió el turno. T12, T5 y T6 no se ejecutaron. Evidencia: `tmp/field_companion/stage1_live/20261119T212352Z/`. Reproducción: `SHARED_SESSION_ENABLED=false FIELD_CHECK_OUTCOME=true STAGE1_LIVE_CONFIRM=1 STAGE1_DATABASE=smart_deal_stage1_live bin/rails runner script/field_companion/run_stage1_live.rb`, con el bucket de producción en el URI del pin. |
| 1 · Comprobación del pin antes de repetir T11 (19-nov-2026). Sin turno nuevo. | Misma candidata y misma BD aislada. El proceso arranca con `KNOWLEDGE_BASE_S3_BUCKET=multimodal-source-destination`, el valor que `run_haiku55_http.rb` asigna en `server_env` antes de que Puma cargue `KbDocument::KB_BUCKET`. KB `Y7RZWMFJSR`. Pin esperado: uid `02ae6128-077b-4c00-8029-f0cf80e0f6c4`, URI `s3://multimodal-source-destination/bulk_uploads/3/2026-08-20/THYSSEN (Manual de Maniobra Universal con MCINV4).pdf`. | **Comprobación detenida antes del Retrieve.** El URI del catálogo ya coincide. `Rag::KnowledgeScopePolicy.authorize_retrieval_set` devuelve `deny` porque las filas locales 131 (`s3_key` relativo, uid `02ae6128-…`) y 134 (`s3_key` absoluto, uid `2365fe86-15d0-4f3e-ae1a-7f3a9cfe2262`) comparten el mismo `canonical_source`. `BedrockRagService#retrieval_filter` devuelve `nil`. Filtro esperado: ese URI de producción. Filtro observado: ninguno. `run_pilot_elevator_t12.rb` rechaza este catálogo con `local manual catalog is ambiguous` y no llama a la KB. No se restauró T10 ni se envió T11. Evidencia: `tmp/field_companion/stage1_live/20261119T213551Z/`. |
| 1 · Catálogo único y T11 (19-nov-2026). Sin commit, sin despliegue, bandera apagada por defecto. | `smart_deal_stage1_live` reconstruida desde el esquema de test y `accounts`, `users`, `kb_documents` de development. Se quitó solo en la base aislada la fila 134. Queda la fila 131, uid `02ae6128-077b-4c00-8029-f0cf80e0f6c4`, y es la única cuyo `canonical_uri` es el pin de producción. Development conserva la fila 134. | **Retrieve previo aceptado; T11 detenido antes del rerank, sin reintento.** El filtro devuelve 16 pasajes y los 16 citan el manual Thyssen esperado. Correlación `query:09061418-62a4-4ad2-80d5-5219b98aefd9`. El intérprete y los dos `Retrieve` del turno también vuelven con pasajes. El ledger bloquea `rerank` antes del SDK: techo `0.118383` USD, tope del proceso `0.059606` USD. El turno queda `pending`, sin respuesta publicada. T12, T5 y T6 no se ejecutaron. Evidencia: `tmp/field_companion/stage1_live/20261119T214335Z/`. |
| 1 · T11/T12 y T5/T6 con presupuesto de rerank (19-nov-2026). Sin commit, sin despliegue, bandera apagada por defecto. | Tope del ledger por turno `1.019606` USD, suficiente para el rerank observado. El intento pending anterior quedó en el caso 1, usuario `stage1-pending-1@danebo.local`, correlación `query:09061418-62a4-4ad2-80d5-5219b98aefd9`. KB `Y7RZWMFJSR` en solo lectura. | **T11 y T5 fallan la aceptación. T12 y T6 no se enviaron porque dependen de ellos.** T11, correlación `query:26694232-5537-4647-8293-0af9befd7585`: p8 queda `complete`, pero al recargar el pendiente sigue siendo q8 «¿Sigue marcando EA?». La respuesta publicada cierra sin pregunta nueva. Primera divergencia de la traza: secuencia 42, `published_answer` sin pregunta; la secuencia 45, `episode_delta`, no cambia el pendiente. T5, correlación `query:86d9d525-d330-4000-b5f6-7a0389d94716`: p2 queda `partial` y la respuesta no pregunta por DFC. Primera divergencia: secuencia 37, `published_answer`; la secuencia 40 deja el pendiente en la pregunta de la pisadera. Gasto medido: 37 333 tokens de entrada, 5 846 de salida, `0.006656` USD de generación y `0.002` USD del rerank de T11. Total `0.008656` USD. Evidencia: `tmp/field_companion/stage1_live/20261119T215845Z/`. |
| 1 · Ronda 1 en vivo, fallo → corrección offline (19-nov-2026). Sin commit, sin despliegue, bandera apagada por defecto. Corrida con `FIELD_CHECK_OUTCOME=true` solo en el proceso, BD aislada `smart_deal_stage1_live`, KB `Y7RZWMFJSR` en solo lectura (`KNOWLEDGE_BASE_S3_BUCKET=multimodal-source-destination`), tope del ledger `1.019606` USD sin ajuste nuevo. | Evidencia `tmp/field_companion/stage1_live/20261119T222529Z/`. Cambios previos a la ronda, con prueba roja primero en `pilot_nov19_regression_test.rb`: `CheckOutcome#leaves_checks_open?` y `CompanionDirectAnswer#open_checks_note` (con parciales sin cerrar y sin datos declarados, «No cierres el caso» y una sola comprobación siguiente, y no se dice «por inercia»), y `AnswerContract.completed_pending?` con `ActiveEpisodeTurn.write_pending!` (con la bandera encendida, una pregunta cuyas partes están todas `complete` no sobrevive a una publicación sin pregunta; `unknown` y `partial` se conservan, por la prueba existente de `corrections`). Antes: corrida `20261119T215845Z`, T11 correlación `query:26694232-5537-4647-8293-0af9befd7585`, `companion_direct` secuencia 37 cerró sin pregunta con la nota «por inercia» y q4/q7 parciales, y la secuencia 45 dejó q8 sin cambios. T5 `query:86d9d525-d330-4000-b5f6-7a0389d94716`, secuencia 33 cerró con p2 parcial. | **Gasto 0,008409 USD.** T11 `query:419be1d7-c303-43da-a2cf-24fc5ebc56bd`: ahora publica una sola pregunta (q9, sin pendiente viejo), pero `perception_applied` secuencia 7 es `invalid_schema` (el intérprete devolvió `pending_questions_part_replies: []` y `pending_resolution_hint`), `route_exit` secuencia 8 cae en `fallback` y `p8 complete` no se guarda. Primera divergencia: secuencia 7. T5 `query:9ff74521-be16-42a3-b318-44a20133459a`: p2 `partial`, publica una pregunta, pero «repite varios cierres», sin cita y sin DFC (secuencia 33 `companion_direct`). T12 y T6 no se enviaron. |
| 1 · Ronda 2 en vivo, fallo → corrección offline. Sin commit, sin despliegue, bandera apagada por defecto. Corrida con `FIELD_CHECK_OUTCOME=true` solo en el proceso, BD aislada `smart_deal_stage1_live`, KB `Y7RZWMFJSR` en solo lectura (`KNOWLEDGE_BASE_S3_BUCKET=multimodal-source-destination`), tope del ledger `1.019606` USD sin ajuste nuevo. | Evidencia `20261119T222949Z/`. Correcciones previas: `TurnPerception.prepare_tool` trata como inerte una lista u objeto **vacío** bajo una clave desconocida, solo con la bandera encendida (prueba con la salida real de T11; lista u objeto con contenido siguen siendo defecto); y la nota de parcial activo de T5 pide una comprobación respaldada por una fuente de este turno, citada `[n]`, sin repetir lo ya reportado. | **Gasto 0,00825 USD.** T11 `query:e37c20fc-33aa-4857-9640-97aa93c5c692`: `perception_applied` válido y `p8 complete` guardado (r7). El generador (secuencia 37) produjo una sola «Siguiente comprobación». La secuencia 43, `answer_presentation` con `fidelity_removed` 1, quitó «Su referencia es RA-94/A-, con 0 V [2]» y la secuencia 44, `companion_publication` `rejected_after_guards` `R5 quote_removed`, sustituyó el turno por el texto de contingencia. Evidencia de la causa: el chunk dice `RA-94/ A- = 0 VOLT`, y `PAIR_PATTERN` exige que no siga una letra a la `V`, así que la fuente no soporta «0 V». Primera divergencia: secuencia 43. T5 `query:6ca75f1d-99a3-41df-903d-66af5e9c6ca7`: el intérprete guardó p2 `complete` y un `not_done` «No llegamos a verificar DCL ni DFC». El bloque lo listó bajo «No lo pidas de nuevo» (también en rondas 0 y 1), el generador escribió «DCL y DFC no verificados… No lo vuelvo a pedir» y preguntó por la guía. Primera divergencia: el bloque de `check_outcome` (secuencia 13). |
| 1 · Ronda 3 en vivo. Sin commit, sin despliegue, bandera apagada por defecto. Corrida con `FIELD_CHECK_OUTCOME=true` solo en el proceso, BD aislada `smart_deal_stage1_live`, KB `Y7RZWMFJSR` en solo lectura (`KNOWLEDGE_BASE_S3_BUCKET=multimodal-source-destination`), tope del ledger `1.019606` USD sin ajuste nuevo. | Evidencia `20261119T223408Z/`. Correcciones previas: `SourceFidelityGuard` lee `N VOLT(S)` de la evidencia como `N V` (solo evidencia, solo con la bandera; «5 V» y «VOLTIMETRO» siguen sin soporte); y `CheckOutcome#lines` separa «Declarado por el técnico como no verificado o inaccesible. No lo pidas de nuevo» (`unknown` y `not_done` de turnos anteriores) de «Declarado en este turno como no hecho todavía. Pide solo lo que no figure arriba como declarado antes, y solo si una fuente de este turno lo respalda y la citas» (`not_done` con la correlación del turno). Pruebas: `source_fidelity_guard_test.rb`, `pilot_nov19_regression_test.rb` (T6 desde el fixture: DCL conserva turnos 3, 5 y 6 y las dos secciones), `turn_perception_test.rb`. | **Gasto 0,012639 USD** (2 rerank, 0,004 USD). **T11 aceptado** `query:e951ce8d-375e-4f31-af99-9e84913013f9`: p8 `complete`, pendiente nuevo q9 «Con la puerta cerrada, ¿el ascensor completa un viaje normal y el display sigue sin mostrar EA?» sin `document_key` vacío, sin repetir q8, `fidelity_removed` 0. **T12 aceptado** `query:b597174a-8def-45d3-8933-a5d3c16cc06e`: p9 `complete`, sin pendiente y sin q9 sintético. **T5 falla la aceptación** `query:73c59b4b-681d-40c5-bb60-035cc68411a1`: p2 `partial`, publica «con la puerta de piso 3 cerrada, ¿el LED DFC del panel está encendido? Según [9]…», sin DCL y sin repetir lo reportado, pero el pendiente guarda el target `{item: título del manual, document_key: "", filename: "", page: ""}`. Causa: `companion_publication_sources` entrega solo `index`, `content`, `document`, `applicability` y `reference_only`, así que `PendingQuestion.cited_targets` no tiene clave, archivo ni página. Primera divergencia: `episode_delta` secuencia 39. **T6 no se envió.** |
| 1 · Cierre de las tres rondas (19-nov-2026). Sin commit, sin despliegue, bandera apagada por defecto. Corrida con `FIELD_CHECK_OUTCOME=true` solo en el proceso, BD aislada `smart_deal_stage1_live`, KB `Y7RZWMFJSR` en solo lectura (`KNOWLEDGE_BASE_S3_BUCKET=multimodal-source-destination`), tope del ledger `1.019606` USD sin ajuste nuevo. | Corrección posterior a la ronda 3, solo offline: `BedrockRagService#companion_source_locator` agrega `document_key`, `filename` y `page` a cada fuente publicada, con la lectura de `CompanionPlan.pending_target`, solo con la bandera encendida (apagada, la fuente conserva sus cinco claves). Prueba `pending_question_test.rb`; se ajustó una expectativa de `companion_direct_route_test.rb` que fijaba los tres campos vacíos con la bandera encendida. Suites completas en primer plano con `FIELD_CHECK_OUTCOME` apagada y con `true`: `5879 runs, 48066 assertions, 0 failures, 0 errors, 187 skips` en ambos modos (base 5867, +12 pruebas). Rubocop sin ofensas. Gasto real de las tres rondas **0,029298 USD** (0,008409 + 0,00825 + 0,012639), más 0,008656 USD de la corrida previa: **0,037954 USD**, solo generación directa y rerank (las llamadas `Retrieve` no se valoran en el ledger). | **T5 y T6 quedan pendientes de validación en vivo.** Se agotaron las tres rondas autorizadas antes de poder comprobar la corrección del target de T5. Pendiente: una ronda más con `STAGE1_TURNS=otis-t5,otis-t6` desde el checkpoint de T4, y confirmar que T6 liquida q3/p3 y no pregunta DFC ni DCL. Riesgo conocido: la separación «declarado antes» y «declarado en este turno» deja la decisión de identidad del dato (DCL ya declarado, DFC nuevo) al generador, sin regla léxica; T6 puede volver a preguntar DCL. Residuo de diseño sin tocar: `R5 quote_removed` sigue descartando el turno entero si el guardián quita una frase con cita, aunque quede otra cita válida y la nota «Omití un valor…». Con la bandera apagada no cambia nada de lo anterior (misma base `2e498a1`). |
| 1 · Ronda 4 en vivo, solo Otis T5 → T6 (20-nov-2026). Sin commit, sin despliegue, bandera apagada por defecto. Corrida con `FIELD_CHECK_OUTCOME=true` solo en el proceso, BD aislada `smart_deal_stage1_live`, KB `Y7RZWMFJSR` en solo lectura, `STAGE1_TURNS=otis-t5,otis-t6`. | Traza de la ronda 3: pregunta publicada «con la puerta de piso 3 cerrada, ¿el LED DFC del panel está encendido?», cita `[9]` = `chunk_p121_2.txt`, p. 121 del manual (p1-123), cuyo texto literal coincide con la cita. El target guardado al recargar traía el título y `document_key`, `filename` y `page` vacíos: la lista de fuentes que lee `PendingQuestion.from_publication` no los llevaba. La condición del runner era `target["document_key"] == ""` (`blank_document_key?`); no compara frases literales ni número de cita (`/\bDFC\b/` es por palabra), así que no se relajó. Cambios offline: `companion_source_locator` normaliza la página `121.0` → `"121"` y cae al `original_source_uri`/`bedrock_source_uri` del chunk; cada fuente lleva `number` (`case_number` o posición) y `cited_targets` resuelve `[n]` por ese número (un caso reabierto numera por `case_number`, no por posición; sin bandera sigue por posición). `observed` del runner nombra ahora el target en blanco. Pruebas: 4 nuevas en `pending_question_test.rb` (réplica de los diez pasajes de la ronda 3 con `[9]`, numeración de caso desplazada, respaldo de URI, paridad sin bandera); 469 pruebas afectadas verdes con la bandera en `false` y en `true`. | **T5 aceptado, T6 aceptado.** T5 `p2 partial`, pregunta DFC sin DCL ni repetición, pendiente `q3/p3`. T6 `p3 complete`, `settled_this_turn=true`, pendiente nulo al recargar, DCL `not_done` sin volver a preguntarlo. **Límite:** en T5 el pendiente quedó con `targets: []` porque el modelo puso la cita `[9]` en un párrafo distinto al de la pregunta, así que `!blank_key` pasó por vacío y el localizador no se ejercitó en vivo; solo está verificado offline. Gasto real de la ronda: 0.005988 USD (T5 0.002846, T6 0.003142; 0 llamadas de rerank). Acumulado de las cuatro rondas: 0.043942 USD. |
| 1 · Rúbrica del caso 29 T5/T6 y correcciones offline (19-nov-2026). Sin commit, sin despliegue, bandera apagada por defecto, sin gasto en vivo. | Rúbrica en `docs/field_companion/DANEBO_GUIONES_REGRESION_2026-11-19.md`: T5 aprueba con `targets: []` si no abre pendiente; si lo abre con cita, el target conserva el documento, el pasaje y la página citados. T5 pide los residuos como explicación más probable, resultado limitado a la maniobra, DCL y DFC no verificados y la sugerencia DFC solo opcional. T6 pide vincular la lectura DFC, registrar la maniobra, DCL no verificado sin repreguntar y estado intacto al recargar. Mensajes y adjuntos originales sin cambios. Evaluación por significado y procedencia, sin frase ni número de cita fijos: `script/field_companion/otis_rubric.rb`, usada por el runner y por 11 pruebas en `otis_case29_rubric_test.rb`. Capturas contra la rúbrica nueva: rondas 3 y 4 de T5 **fallan** (explicación de los residuos y fuente del pendiente); ronda 4 de T6 **pasa**. Trazas: (1) ronda 4 T5, el generador puso `[9]` en «Siguiente comprobación (DFC): …» y la pregunta sola en el párrafo siguiente, y `from_publication` solo leía el párrafo de la pregunta, por eso `targets: []`; (2) el prompt base manda «dejar abierta su relación con la falla», y las dos rondas dijeron solo «hipótesis». Correcciones, ambas con bandera encendida y sin regla de Otis: `PendingQuestion.from_publication` lee también el párrafo inmediato anterior solo si es la etiqueta de la comprobación; `CompanionDirectAnswer#intervention_note` (técnico turno ≥ 4) pide nombrar la intervención como la explicación más probable, sin `[n]`, sin darla por causa confirmada. Se conservan las 4 pruebas del localizador de la ronda 4. | **Offline aprobado en ambos modos.** Pruebas afectadas 483, y suites completas 5897 pruebas, 0 fallos, con `FIELD_CHECK_OUTCOME` apagada y encendida. Rubocop limpio. **Corrida en vivo T1 → T6 pendiente:** T1 y T3 son fotos y el repositorio no tiene los bytes de las fotos 58 y 59 (solo SHA-256 y la visión capturada); `run_stage1_live.rb` no tiene camino de foto. Gasto en vivo de esta etapa: 0. |
| 1 · Corrida en vivo Otis T1 → T6 desde caso nuevo (20-nov-2026, caso local 11). Sin commit, sin despliegue, bandera apagada por defecto. | BD local aislada `smart_deal_stage1_live`, KB `Y7RZWMFJSR` solo lectura, estado encadenado sin checkpoints. Fotos re-codificadas con letterbox 576×448 (no son los bytes originales; `photos.json`). T1 completó; el juez falló por error del runner (`opened` nulo), no del producto; reevaluado con la rúbrica, **pasa**. T2, T3 y T4 **pasan**. T5 completó pero **falla por significado**: `companion_reference_filter` (`operation_unit?` por el verbo «retirar» narrado) borró la oración con el resultado de la prueba; el resto (limpieza como explicación más probable, DCL y DFC no verificados, `targets: []`) es correcto. Varios fallos que marcó el runner en T5 son defectos de la rúbrica (`p2` fijo, regla de pendiente y DFC gruesas, regex de residuos sin «limpieza»). T6 **falla**: repregunta «¿DCL aparece activo…?» aunque el contexto del generador traía DCL tres veces como «No lo pidas de nuevo»; el intérprete no registró el check del turno ni `part_replies` y el pendiente p5 siguió abierto. Evidencia: `tmp/field_companion/stage1_live/20261120T012019Z/`. | Gasto 0.049734 USD (generación 0.016104, rerank 6×0.002, visión 0.02163); acumulado ≈ 0.093676 USD. Corrida consumida; otra requiere autorización. | Pendiente: corregir causas genéricas (filtro de referencia con acciones ya hechas, repregunta de no verificados) y defectos de rúbrica/runner antes de repetir. |
| 1 · Correcciones offline tras la corrida Otis T1 → T6 (20-nov-2026). Sin commit, sin despliegue, bandera apagada por defecto, sin gasto. | **T5.** Causa 1: `operation_unit?` leía «retiré/retirar» narrado como instrucción y `companion_reference_filter` borraba la oración con el resultado. Ahora, con la bandera, una acción que el técnico ya reportó (misma raíz, tras «después de/tras/luego de/al», sin negación) se conserva. Causa 2: «no.volvio» (punto por espacio) no coincidía con el texto literal y el 0102 se perdía de las observaciones; `literal_fragment?` pliega esos puntos. Causa 3: la pregunta «¿Cuántos cierres seguidos…?» salió de la nota de intervención, que no dejaba cerrar sin pedir otra comprobación; ahora cerrar con lo no verificado prevalece y solo se pregunta por una comprobación distinta respaldada por una fuente del turno. Causa 4: un pendiente que nadie vinculó (q4) seguía abierto tras una publicación de cierre; se limpia solo si ningún parte tiene respuesta, la publicación no lo muestra y el turno reportó un resultado de prueba (un `check` con su correlation id); el test piloto «keeps a pending nobody answered» pasa a exigir además que no haya check del turno. **T6.** `Rag::DeclaredUnverified` detecta códigos en mayúsculas declarados no verificados (`not_done`) y no reportados después; si la pregunta publicada los repite, `finish_companion_turn_generation` la descarta (nunca deja texto vacío) y `install_pending!` no la persiste (`pending_declared_unverified`). La lectura de DFC se registra aunque T5 cerrara sin pregunta. **Rúbrica y runner.** La comprobación previa sale del estado real (`pending_before`, sin `p2`); el alcance se evalúa en lo que la respuesta afirma; «limpieza/retiro» son equivalentes; `opened` nulo en T1 ya no rompe el juez; T6 juzga `dcl_kept_unverified` por estado. **Fotos.** `script/field_companion/photo_prep.rb` (letterbox 576×448, fondo gris 128, JPEG q90 sin metadatos, libvips 8.18.0); fuentes en `test/fixtures/files/field_companion/otis_case29/` con SHA-256 de origen y de salida (T1 `2277e269…`, T3 `fb8d4b0f…`) idénticos a los de la corrida; `photos.json` registra parámetros y coincidencia. | Tests nuevos: `declared_unverified_test` (7), `otis_case29_replay_test` (9, borradores reales de T5/T6 con bandera encendida y apagada, recarga), `otis_case29_runner_test` (4), rúbrica (18), filtro, percepción, contrato y piloto. Suites completas, una tras otra: bandera apagada **5930 runs, 0 fallos**; `FIELD_CHECK_OUTCOME=true` **5930 runs, 0 fallos**; rubocop limpio. Una primera pasada con `superseded_pending?` demasiado amplio rompió 4 tests de la jornada Thyssen (limpiaba el pendiente de ruido ante una simple lectura); se acotó a turnos con resultado de prueba. Evidencia: `tmp/field_companion/stage1_offline/20261120-replay/`. | Gasto 0 USD; acumulado ≈ 0.093676 USD. | Pendiente: la siguiente corrida en vivo necesita autorización nueva. Riesgos del modelo que solo ese ensayo mide: que el generador cierre sin pregunta y que el intérprete registre el `check` de T6. |
| 1 · Auditoría de procedencia y correcciones offline tras la corrida Otis T1 → T6 `20261120T121417Z` (20-nov-2026). Sin commit, sin despliegue, bandera apagada por defecto, sin corrida en vivo, sin gasto. | **Trazado capa por capa.** Reproducido offline desde las capturas antes de corregir: `CompanionClaimBacking` con las fuentes guardadas da las mismas eliminaciones; la rúbrica sobre los `summary.json` da los mismos seis veredictos; el replay encadenado con las tres correcciones revertidas da los mismos fallos de T5 y T6. p. 121 en T5: [13] es el chunk `83b621af928e` de B p. 121 (NE300, «Señal "DFC" cortada», otro controlador). La tabla de LED de A p. 121 (`0c89803168c5`) se recuperó pero no llegó al prompt de T5; llegó a T6 como [12]. Primera divergencia: T2 y T3, `companion_claim_backing` (`CitedParaphrase#uncovered?`: «tabla», «ocurre», «faltar», «porque» y «cerró» frente a «desaparecer», «perdido» y «cerrar»); T5, `perception_applied` (`literal_checks` descartaba el check entero por un `result` no literal); T6, `install_pending!` (`pending_overflow`: 3945 de 4096 bytes, y la pregunta de rótulo se mostraba sin guardarse); T1 y T3, `companion_direct` (el borrador repitió «¿frontal o trasera?»); T4, rúbrica (leía DCL solo de observaciones). **Cambios generales.** `CitedParaphrase`: marcos retóricos, raíz verbal, sinónimos de pérdida de señal, y rechazo de nombrar una sola alternativa de «A, B o C» como la perdida. `TurnPerception.literal_checks`: con la bandera, solo se descarta el resultado no literal. `ActiveEpisodeTurn.install_pending!`: con la bandera, cualquier pregunta publicada deja caer los extractos reconstruibles. `BedrockRagService#controller_label_pending`: la regla del rótulo, extraída sin cambiar su lógica. Rúbrica y runner: T1 pide el evento del historial o una lectura equivalente; T2 no impone DCL; T3 exige avanzar y no repetir la pregunta abierta; T4 lee DCL del check persistido; T5 acepta un párrafo de alcance; T5 y T6 conservan el límite de aplicabilidad si citan la tabla de DFC; T6 exige que la pregunta publicada sea el pendiente. Pruebas: `cited_paraphrase_test` (+5), `turn_perception_test` (+3), `otis_case29_rubric_test` (+9 y fixtures con el aviso de referencia), `otis_case29_runner_test` (+1) y `otis_case29_full_replay_test` (9, nuevo; fixture `otis_case29_live_20261120T121417Z.json`; encadena T1 → T6 con percepción, reductor, publicación, recarga y rúbrica reales). Suites completas, una tras otra: `5956 runs, 48493 assertions, 0 failures, 0 errors, 187 skips` con `FIELD_CHECK_OUTCOME` sin definir y con `true`. Rubocop limpio. Evidencia: `tmp/field_companion/stage1_offline/20261120T130556Z/`. | **Replay offline con bandera encendida:** T2, T4, T5 y T6 aceptados; T1 y T3 **siguen fallando** por lo que el modelo redactó (T1 no pide el evento; T3 repite la pregunta abierta), sin etapa determinista que lo cambie. Con la bandera apagada el comportamiento es el de la base (T5 pierde las declaraciones; T6 muestra una pregunta que no guarda). **Indeterminado:** compatibilidad de GECGB y GECB con las páginas citadas (los alias del índice no la prueban; el catálogo declara ambos tomos sin marca ni designador) y las páginas completas de B p. 85, B p. 22 y A p. 121 (solo existen los chunks que `Retrieve` devolvió). | Pendiente: una corrida en vivo autorizada para medir T1 y T3 (candidatas: pedir el evento o código antes de preguntar por una variante del manual; no repetir una pregunta abierta que el técnico no contestó). Hoy no hay prueba de que un cambio de prompt las resuelva. |
| 1 · Validación en vivo de la fase 1: tres replays completos de Otis T1 → T6 (20-nov-2026), un caso nuevo cada uno, mismos adjuntos, BD local `smart_deal_stage1_live`, KB `Y7RZWMFJSR` solo lectura, `FIELD_CHECK_OUTCOME` solo en el proceso, estado encadenado sin checkpoints. Sin commit, sin despliegue, bandera apagada por defecto. | **Resumen entre turnos (explicación).** No sustituye nada de lo que el generador necesita. `CompanionDirectAnswer.prepare` arma el prompt con bloques separados: «Mensaje de este turno» (el último mensaje, literal), la línea de referencia, el bloque «Caso:» (`SessionContextBuilder`: objetivo, identidad, observaciones, reportes de comprobaciones no hechas; `CheckOutcome`: «Estado de la comprobación:»), la evidencia de foto, «Fuentes de este turno» (los chunks numerados que respaldan las citas) y el historial de turnos. La pregunta pendiente viaja como «Comprobación activa qN.pM «…»» dentro de «Estado de la comprobación»; no se pierde. Lo que el resumen sí puede hacer es ocultar al generador que el evento falta (T1) o que su propia pregunta sigue abierta (T3); por eso la línea de referencia (`BedrockRagService#reference_context_text`) añade, solo con la bandera, `REFERENCE_EVENT_REQUEST` y `REFERENCE_OPEN_QUESTION`. Con la bandera apagada la línea es la base. Comparten la ruta de referencia los guiones 25, 26, 28 y 29; el 26 no es reproducible (esquema antiguo de la herramienta). **Resultado por intento** (evidencia en `tmp/field_companion/stage1_live/`): replay 1 `20261120T133511Z`: T1–T4 fallan, T5 y T6 aceptados; replay 2 `20261120T134952Z`: T1–T3 aceptados, T4–T6 fallan; replay 3 `20261120T141251Z`: T1–T4 fallan, T5 y T6 aceptados. Ningún replay pasó los seis turnos; el presupuesto de tres replays está agotado. **Diagnóstico replay 3 (capa por capa).** T1: interpretación, Retrieve, rerank y prompt correctos (el contexto contenía la petición del evento); el borrador pidió el código de la consola; `companion_claim_backing` quitó la única frase citada, una promesa («Si me lo indicas, lo comparo con la tabla [3]»), y como ninguna afirmación citada sobrevivió, `finish_companion_turn_generation` marcó `:abstained` y `reference_fallback` publicó «No encontré evidencia suficiente…» más la pregunta de rótulo. Causa: la caída a rechazo cuando no queda cita, no el generador. Mismo patrón en el replay 1; el replay 2 pasó porque su borrador citaba una frase respaldada. T2: respuesta correcta y citada [1][2] (p. 22 y p. 85 contienen la fila 0102); la rúbrica falló porque exigía el `tooltip_excerpt`, que solo existe si la respuesta cita textualmente; falla de la rúbrica, no de Danebo. T3 y T4: indeterminados como defecto de código. El contexto era el esperado (DCL declarado sin verificar, «No la repitas», foto «Guía/umbral… DEGRADED»); el generador preguntó por «ajustes mecánicos» genéricos (T3) y en T4 no preguntó nada («La guía sucia sigue siendo solo una observación… no la relaciono»). No hay etapa determinista que lo cause y no hay réplica en vivo restante para medir un cambio de prompt; queda pendiente. **Cambios de esta tanda (todos con la bandera; apagada = base).** `BedrockRagService#event_request_result`: si el caso abrió con un síntoma sin evento y el borrador pidió el evento, no se reemplaza por el rechazo; el texto se corta en la pregunta y se guarda como pendiente. `ActiveEpisodeTurn.superseded_pending?`: un pendiente respondido en parte se cierra si el turno trae un resultado de prueba y la publicación no lo muestra. `PendingQuestion.without_citation_tail`: la explicación tras la pregunta no impide guardarla. `CitedParaphrase`: marcos retóricos, `check?`, «alguna/cualquiera», cambio de raíz verbal. `CheckOutcome`: la línea «declarado en este turno». Rúbrica: T5 acepta «se limita a la prueba»; T2 acepta la fuente que recibió el generador (`generator_sources`, ahora registrada por el runner). Test que cambió de expectativa: `pilot_nov19_regression_test` «keeps a partial pending unless the turn reported a test result…» (misma entrada que T5 en vivo, replay 2: antes se esperaba conservar q2; la evidencia muestra que el cierre ya no lo pregunta). Pruebas nuevas: `otis_case29_replay2_test`, `otis_case29_replay3_test`, `otis_case29_live_run2_test`, `pending_budget_test` (guardar una pregunta cerca de 4 KB conserva observaciones y checks: solo se descartan extractos y, si no cabe, `pending_overflow` restaura el estado), rúbrica y `pending_question_test`. Suites completas, una tras otra: `5986 runs, 49451 assertions, 0 failures, 0 errors, 187 skips` con la bandera sin definir y con `true`. | Offline con la bandera encendida: T1 (con el borrador del replay 3), T2 y los seis turnos del replay 2 pasan. **Indeterminado:** compatibilidad de GECGB con las páginas citadas; páginas completas de B p. 85, B p. 22 y A p. 121. | Pendiente: T3 y T4 del replay 3 (el generador no usó la foto ni la pregunta abierta para avanzar); la corrección de T1 y la de T2 no se midieron en vivo. Cualquier replay adicional necesita autorización nueva. |
| 1 · Cierre en vivo de Otis T1 → T6 (20-nov-2026), a partir del replay que más avanzó (`20261120T134952Z`). Hasta 10 replays autorizados. Sin commit, sin despliegue, bandera apagada por defecto. | Cuatro replays nuevos, caso nuevo cada uno, estado encadenado, BD `smart_deal_stage1_live`, KB solo lectura. `20261120T200327Z`: T1 y T6 pasan; T2 cae en `companion_claim_backing` (la fila Premier dice «perdido DCL,DFC ó DW» y la frase añadió «señales»); T5, `companion_reference_filter` borró «Lo más probable es que retirar…» porque «retirar» no iba precedido de «tras». `20261120T201126Z`: T1, T3, T5 y T6 pasan; T2 sigue en la guarda («no aparecieron» no se leía como «desaparecer» ni «perdido»); T4 repreguntó la forma del síntoma. `20261120T201453Z`: T1–T4 pasan; T5, el intérprete no emitió el check «No llegamos a verificar DCL ni DFC» (`interpreter_raw` sin `checks`); T6 hereda la falta de DFC y la rúbrica no reconocía la pregunta guardada cuando el pendiente conserva el texto delante de «¿». `20261120T201931Z`: **T1–T6 aceptados.** EXIT 0. Gasto 0.047097 USD. Al recargar, T5 sin pendiente y con DCL, DFC y el tramo «No llegamos a verificar DCL ni DFC» en `not_done`; T6 solo la pregunta de rótulo (`type: controller`), DCL sigue `not_done` y se conserva el hilo DFC. **Correcciones, bandera encendida.** `CitedParaphrase`: «no aparecieron» cuenta como la pérdida que la fila dice («desaparecer», «perdido»), y sin la negación no. «señales» queda cubierta solo si esa misma cláusula lista al menos dos anclas en mayúsculas unidas por la alternativa (DCL, DFC o DW). Tratar «señal» como marco dejó pasar «la señal es ^DCL» en puerta trasera; la suite con la bandera apagada lo cazó (1 fallo en `OtisCase29FullReplayTest`) y se revirtió antes de otro replay. `DocumentIdentityScope.reported_action_narration?`: «lo más probable es que» más infinitivo de una acción ya reportada no es una instrucción; «debas retirar» sigue siéndolo. `TurnPerception.recover_stated_not_done`: si el intérprete omite «no llegamos a verificar…», el tramo literal del turno se guarda como `not_done`. Rúbrica: la pregunta publicada y el pendiente coinciden por el «¿…?» aunque el pendiente conserve la cláusula anterior. | El objetivo de la fase 1 para este guion quedó cumplido en una misma corrida (`20261120T201931Z`). Quedan 6 de los 10 replays sin usar. **Indeterminado:** compatibilidad de GECGB y las páginas completas de B p. 85, B p. 22 y A p. 121. | Suites de esta tanda, seguidas y en primer plano: `bin/rails test` y `FIELD_CHECK_OUTCOME=true bin/rails test`. Cada una, 5992 corridas, 49470 aserciones, 0 fallos, 0 errores, 187 omisiones. RuboCop limpio en los cuatro archivos tocados. Commit posterior `18e3fc74`, sin despliegue. La bandera sigue apagada por defecto. |
| 1 · Thyssen T11 → T12 sobre `18e3fc74` (20-nov-2026). Una corrida. Sin despliegue, bandera apagada por defecto. | La sesión conservaba `STAGE1_FULL=otis`, así que la primera invocación repitió Otis completo: `20261120T203658Z`, 0.049193 USD. T1, T2, T5 y T6 aceptados; T3 repitió «¿delantera o trasera?» (`advances_from_photo_and_report`); T4 no preguntó el impedimento. No es el ensayo de Thyssen. Con `STAGE1_FULL` fuera y `STAGE1_TURNS=thyssen-t11,thyssen-t12`: `20261120T203919Z`, EXIT 2, 0.005485 USD. T11 `query:1f605982-6be0-4f5b-86cd-62afe0e37587`: p8 `complete`, pendiente nulo. El borrador (`companion_direct`, secuencia 37) ya cerró sin pregunta; las guardas no quitaron ninguna. El prompt traía «No cierres el caso… pide una sola comprobación siguiente» y, a continuación, «esto prevalece sobre pedir la siguiente comprobación». T12 no se envió. | **Corrección offline, bandera encendida.** `CompanionDirectAnswer#intervention_closing`: si la comprobación activa quedó contestada y una parte anterior sigue `partial`, la nota de intervención no autoriza el cierre. Si la activa sigue en parte (Otis T5) o no queda nada abierto (Otis T6), el cierre sigue prevaleciendo. Con la bandera apagada la nota no existe. Pruebas `pilot_nov19_regression_test` y `answer_contract_test`: 76 corridas, 925 aserciones, 0 fallos, en los dos modos. | Medido en `20261120T204305Z`. La bandera no pasa a ser el default. |
| 1 · Remedición T11 → T12 (20-nov-2026), misma corrección de la nota de intervención, sin commit de esa corrección. Sin despliegue. | `20261120T204305Z`. EXIT 2. Gasto 0.010845 USD. T11 aceptado `query:dd750efa-2965-43d7-8ae4-9f3dc4a698d6`: p8 `complete`, pendiente q9 «¿El ascensor arranca, completa el recorrido, y P28 se mantiene en +110 Vcc sin que reaparezca EA?» con target p. 9 del manual Thyssen. T12 `query:bf91f53b-de04-4072-92c8-05bb20255481`: p9 no quedó `complete` y el pendiente se limpió. | **Primera capa: interpretación.** El intérprete marcó q9.p9 `partial` y citó solo «la maniobra se completa». La pregunta publicada en T11 pedía además que P28 siguiera en +110 Vcc; el técnico confirmó la maniobra, el enclavamiento y el display sin EA, y no repitió P28. **Efecto:** `AnswerContract` rechazó ese parcial por presupuesto (`refused: budget`): un parcial no desplaza contexto viejo y, sin extractos, el episodio no cabe en 4096 bytes. `active` quedó vacío, el prompt volvió a «prevalece sobre pedir la siguiente comprobación» y el borrador cerró el caso listando «varios viajes seguidos» como no verificado. | No se fuerza `complete`: el técnico no confirmó que P28 se mantuviera en +110 Vcc. La bandera no pasa a ser el default. |
| 1 · Pregunta de T11 sin repetir la lectura (20-nov-2026). Sin commit, sin despliegue, bandera apagada por defecto. | Corrección en `intervention_closing`, solo cuando la comprobación activa ya quedó contestada y queda una parte anterior en `partial`: la lectura y el cambio de síntoma de este turno se anotan y no entran como condición de la pregunta; la pregunta pide si la maniobra se completa y si esa falla vuelve. Pruebas `pilot_nov19_regression_test` y `answer_contract_test`: 76 corridas, 931 aserciones, 0 fallos, bandera apagada y encendida. Otis T5 conserva el cierre y no recibe esa frase. | `20261120T210829Z`. EXIT 0. Gasto 0.009603 USD. T11 `query:b4502fa1-a62a-4c1f-8177-6a43115728d9`: anota P28 en +110 Vcc y que EA desapareció, y pregunta «¿la maniobra se completa y EA vuelve a aparecer?». T12 `query:2521a9ec-469f-4a2c-a399-18ed833feb94`: p9 `complete`. El texto publicado pide además otro ciclo («la maniobra se completa de nuevo… y EA no reaparece»). El runner lo acepta porque p9 quedó completo y esa pregunta no es la misma que la guardada. El guion pide no ordenar más ciclos. | La bandera no pasa a ser el default. |
| 1 · Suite y Otis T1–T6 antes de encender la bandera por defecto (20-nov-2026). Sin cambio de default, sin quitar el camino viejo. | Suites seguidas: `bin/rails test` y `FIELD_CHECK_OUTCOME=true bin/rails test`. Cada una, 5992 corridas, 49483 aserciones, 0 fallos, 0 errores, 187 omisiones. Vivo `20261120T223742Z`, EXIT 2, 0.049698 USD. T2 y T6 aceptados. T1, T3, T4 y T5 no. | **Primera capa, T1: `answer_safety`.** El borrador preguntó el código o evento de la consola. La guarda lo quitó (señal S3) y, al no quedar un «?», la ruta de referencia agregó la pregunta del rótulo. T3 preguntó el estado de M-3-1-2 y M-3-1-3. T4 y T5 repitieron esa pregunta. | La bandera sigue apagada por defecto. No se retira el camino viejo. |
| 1 · Cierre de la fase: Otis 29 T1–T6 y Thyssen 28 T11–T12 por significado (21-nov-2026). Sin cambio de default, sin quitar el camino viejo, sin despliegue. | Otis en vivo `20261120T232246Z`, EXIT 0, 0.045049 USD: T1–T6 aceptados. Thyssen en vivo `20261121T004735Z`, EXIT 0, 0.009569 USD. T11 anota P28 en +110 Vcc y que EA desapareció, y pregunta si la maniobra se completa y si EA vuelve. T12 deja p9 `complete`, no publica pregunta y no ordena otro ciclo: la maniobra se completa, la confirmación de puerta actúa, el display no muestra EA ni otra falla, y la causa no queda confirmada. Suites seguidas sobre este árbol: `bin/rails test` 6006 corridas, 49639 aserciones, 0 fallos, 187 omisiones; `FIELD_CHECK_OUTCOME=true bin/rails test` 6006 corridas, 49640 aserciones, 0 fallos, 187 omisiones. | **Capas de T12, en el orden en que aparecieron.** El cierre no se publicaba: la nota de T11 seguía mandando cuando el técnico ya había dado el resultado; una cita unida con «y» no era literal; «uso normal» exigía evidencia; el borrador volvía a pedir ciclos con otra redacción; un parcial o una cita no literal dejaban p9 abierto; y, al quedarse sin citas, el filtro de identidad sustituía el cierre por el rechazo y repreguntaba la comprobación. Con la bandera, el resultado reportado cierra esa comprobación y no se publica otra pregunta. Otis T5 no entra en esa rama. **Indeterminado:** compatibilidad de GECGB y las páginas completas de B p. 85, B p. 22 y A p. 121. | La bandera sigue apagada por defecto. `capture_pending!`, `direct_documented_question` y `CompoundCheckReply` siguen. La etapa 2 es la que decide el default. |
| 2 · **Cerrada offline** (21-nov-2026). Sin commit, sin corrida en vivo, sin despliegue. `FIELD_CHECK_OUTCOME` encendida por defecto; `false` explícito conserva el camino viejo, que no se borró. | Base medida `941b083`. Código: `missing` opcional en `part_replies` (solo el esquema y la guía con la bandera encendida; `PROMPT` y su SHA no cambian) y trazado en `check_outcome`; el bloque de «Estado de la comprobación» no cambia y sigue mostrando `r1`. `Rag::QuestionContract` (una pregunta; tras un cierre limpio, otra solo si cita `[n]`) entre la generación y la publicación, solo en turno directo. `PendingQuestion.from_publication` es el único escritor de pendiente con la bandera encendida. Retirados con la bandera encendida, cada uno con prueba de paridad en los dos estados (`stage2_retirement_test`): las dos funciones de `CompoundCheckReply`, `complete_literal_reply`, `open_reply?` en la ruta con contrato, `err14_followup`, `STATED_TEMPERATURE`. Aceptación sintética y guiones 23 T2, 24 T7, 26 T4, 28 T11/T12, 29 T5/T6 en `pilot_nov19_regression_test`. Pruebas nuevas: `question_contract_test` (17), `stage2_retirement_test` (7), `check_outcome_flag_test`, casos nuevos de `answer_contract_test` y de `otis_case29_runner_test`. Suites seguidas, en primer plano y sin `STAGE1_FULL` exportado: `FIELD_CHECK_OUTCOME=false bin/rails test` 6054 corridas, 49935 aserciones, 0 fallos, 187 omisiones; `bin/rails test` 6054 / 49937, 0 fallos; `FIELD_CHECK_OUTCOME=true bin/rails test` 6054 / 49937, 0 fallos. Rubocop limpio en los archivos tocados. En el sandbox, `PilotMetricsCommandTest` falla por `find: sysconf(_SC_ARG_MAX)` y pasa fuera de él. | **Decisión del pendiente sin cita.** `targets: []` se conserva si el turno no cerró una comprobación limpia (`CheckOutcome#closes_clean?`: la activa quedó `complete` o `unknown` y no queda una parte anterior en `partial` sin declarar no verificada): 24 T7 y 28 T11 siguen preguntando. Si la cierra limpia, una pregunta sin `[n]` se quita (también el imperativo con rótulo y sin `?`, 26 T4) y no se instala pendiente: 28 T12 y 29 T6 cierran sin pedir otro ciclo. Una pregunta anterior que es solo pregunta y no cita se descarta (una sola pregunta). **Límite conocido:** mientras una parte anterior siga `partial`, una pregunta no citada que no sea esa parte se conserva, porque Ruby no decide por léxico si la pregunta es la debida. En la captura de 28 T12 de la sesión del 18-nov eso ocurre con `p2`, así que su prueba con la bandera encendida liquida ese parcial antiguo. **Sin medir (corrida en vivo pendiente):** (1) la guía de `missing` y de cobertura por significado del intérprete: 23 T2 y 24 T9 con la bandera encendida usan un doble que sigue esa guía en vez de la salida capturada, que era del prompt viejo; (2) sin `err14_followup`, el generador debe preguntar por el ventilador por su bloque; la prueba de Err14 con la bandera encendida usa un borrador doble; (3) la cobertura sin `recover`: con la salida capturada sin `part_replies`, la parte queda abierta. **Etapas 3, 4 y 5 no se tocan.** La etapa 3 solo anota que parte del camino nuevo por defecto. El runner `run_stage1_live.rb` queda listo (`STAGE1_FULL=otis` y `STAGE1_FULL=case23`, Fermator VF5+ T1–T3 con estado encadenado). La corrida `20261121T012759Z` murió en la sonda (`reason: filter`, `filter_uris` vacío) por la política de recuperación: VF5 (`kb_documents` 122) es `tenant_private` de la cuenta 1 y el runner, como cuenta 3, creó una copia (137); dos filas para el mismo objeto hacen que `authorize_retrieval_set` niegue el conjunto. Corrección: el caso 23 corre como la cuenta dueña del manual (`owner_account!`), el runner nunca crea una copia de un manual ajeno, y la sonda informa política, cuenta y filas cuando el filtro sale vacío. La fila 137 se borró de `smart_deal_stage1_live` (sin referencias). Pruebas offline en `otis_case29_runner_test`. |
| 2 · Fase 2: O3 mínimo y caso Thyssen B (23-nov-2026). **Cerrada offline.** Sin commit, sin despliegue, sin corrida en vivo: los replays en vivo de Thyssen B quedan para Codex (máximo tres). `FIELD_CHECK_OUTCOME=false` sigue como ruta de vuelta. Haiku sigue como generador. | Base `941b083` con el árbol sin commit. **O3:** `Rag::FollowupQuestion` lee una sola pregunta de seguimiento como campo `<seguimiento origen="terreno\|manual" fuente="n">` (contrato agregado al prompt de sistema solo con la bandera encendida; `companion_direct.txt` volvió al texto de `941b083`). Ruby valida la procedencia: la aclaración de terreno vale sin cita, no se atribuye al manual, no trae valores que el técnico no dio ni bornes ajenos al caso; la comprobación del manual exige fuente citable y aplicable, con sus bornes y valores en esa fuente o en el texto del técnico. Se descarta la pregunta que repite un dato declarado no verificado, una parte ya respondida con otras palabras, o solo lo que este turno informó. La misma línea se publica y se instala como pendiente (`from_publication`), en texto, foto, camino de referencia y respaldo de referencia. Sin campo, el borrador sigue el camino en prosa. Una foto que no pregunta resuelve la pendiente por la misma regla que un turno de texto (`install_published_pending!` → `write_pending!`). **Retirados por estar atados a frases del guion A:** las cuatro excepciones léxicas de `QuestionContract`, `keep_asked_question!`, la rama `surviving_question` («¿» en el texto), `motion_report_reply`, las cinco notas del reductor (`note_settled_motion`, `note_visible_defect`, `note_alignment_closed`, `note_reading_reference`, `note_reported_code`), la regla de «no termina de cerrar» y la excepción de «residuo» en `choice_left_unanswered?`, la frase de «se mueve al intentar la maniobra» del prompt y `listed_with_non_led?`, que rompía la repetición D5 (`altius_d8`, `tokibat_dl27`); la reemplaza `listed_as_in_evidence`, que exime solo una lista de códigos copiada literal de la evidencia. **Generalizados:** `functional_result_reported?` / `functional_check_opened?` (vocabulario de maniobra completa y falla ausente, con negación), cita de `opened_functional_reply` y nota de elección no respondida. **Caso B:** guion en `DANEBO_GUIONES_REGRESION_2026-11-19.md` (caso 28), runner `STAGE1_FULL=thyssen` (5 turnos, foto en T4, `Stage1Live::THYSSEN_B`), rúbrica `script/field_companion/thyssen_rubric.rb`. **Pruebas nuevas:** `followup_question_test` (20), `followup_question_publication_test` (5), `functional_report_test` (3), rúbrica B y forma del caso en `otis_case29_runner_test`, foto sin pregunta en `answer_contract_test`, paráfrasis sin excepción en `question_contract_test`, informe sin respuesta de parte en `turn_perception_test`, notas por frase ausentes en `work_context_reducer_test`, decisión que sostiene la referencia en `unconfirmed_applicability_test`, contraejemplo de lista LED en `answer_safety_processor_test`. **Suites:** `FIELD_CHECK_OUTCOME=false bin/rails test` 6103 corridas, 0 fallos, 187 omisiones; `FIELD_CHECK_OUTCOME=true bin/rails test` 6103 corridas, 0 fallos, 187 omisiones (fuera del sandbox). Otis 29, Fermator 23 y archivos de la etapa 2: 175 corridas, 0 fallos, 0 omisiones en los dos estados. | **Thyssen B offline es sintético:** no hay captura del caso B, así que T1–T5 se validan con la rúbrica sobre publicaciones de prueba (paráfrasis y contraejemplos), con el camino directo completo para la forma de T4 y con el cierre de T5 por `functional_result_reported?`. **Sin medir hasta el replay:** que Haiku emita el campo `<seguimiento>`; que el filtro de identidad no quite la lectura del técnico en T4 (traza `20261121T193055Z`); que el intérprete envíe `part_replies` sin `motion_report_reply`. Si no emite el campo, rige el camino en prosa con `QuestionContract` estricto. **Comando para Codex** (red completa, BD `smart_deal_stage1_live`): `env -u BUNDLE_PATH -u GEM_SPEC_CACHE -u STAGE1_TURNS KNOWLEDGE_BASE_S3_BUCKET=multimodal-source-destination SHARED_SESSION_ENABLED=false FIELD_CHECK_OUTCOME=true STAGE1_LIVE_CONFIRM=1 STAGE1_FULL=thyssen STAGE1_DATABASE=smart_deal_stage1_live RAILS_ENV=development bin/rails runner script/field_companion/run_stage1_live.rb`. |
| 2 · Thyssen B en vivo (23-nov-2026). **4/5, pendiente de aprobación.** | Corrida `20261123T135224Z`, caso nuevo 103, EXIT 2. Base `941b0832eb138d48b2b3e6a097cc51a46de007eb`, árbol completo al ejecutar `4a527a8a8983e642f1abc310841ed7eef885338f` (52 modificadas y 10 nuevas), `candidate.diff_sha256` `08dc55afb8c16c20a4bef22401dc17e40b5b900b9724e2147a77baed142f4f54`. BD local `smart_deal_stage1_live`, KB de producción solo lectura, Haiku. T1 texto, foto en T4, estado encadenado. Gasto estimado `0.047009 USD` (`spend.json`), **1/3 replays usados, 2 disponibles para revisiones corregidas y validadas offline**. Trazas en `tmp/field_companion/stage1_live/20261123T135224Z/`: `candidate.json`, `thyssen_probe.json`, `photos.json`, `spend.json`, y en `thyssen-t1` a `thyssen-t5` sus `capture.json`, `summary.json`, `published.txt` y `reloaded_state.json`. | **T1 PASS** `query:828772c8-50ab-4eef-823f-db9ed64ac2ba`, trinco. **T2 PASS** `query:e040d958-6e4f-4fb1-9bec-492fa17d5f1d`, resultado de la corrección. **T3 PASS** `query:ab802b58-6217-4202-b905-a363631c0dcf`, EA persiste y pregunta por la conexión P28. El intérprete dejó q2/p2 parcial (sec. 6, 13); ese estado llegó a T4/T5. **T4 FAIL** `photo:6032a895-2dce-45c4-b3c1-92fcaaf237c7`, `asks_contact` y `reference_not_asked_again`. Conservó los 0 Vcc del técnico y los +110 Vcc documentados. Haiku emitió un campo de manual que pregunta por tensión entre RA-30/A4+ y RA-94/A- (sec. 43), en vez de pedir qué observó en el contacto. `FollowupQuestion.manual_rejection` comprobó términos de [4] p. 10 y aceptó (sec. 44). El camino de referencia adjunta el campo después de filtrar la prosa; q4 es igual a lo publicado y conserva el target p. 10. Las citas [3]/[4] pasaron (sec. 46/48) y se ocultaron en la entrega de foto (sec. 49, `SourcesVisibility`). La medición pedida aparece ya en el borrador; es un fallo de producto, no de recuperación ni de rúbrica. **T5 PASS** `query:72e56601-86b3-447d-88b1-806f73bdf20a`, cerró el resultado informado y limpió q4 sin otro ciclo. Recibió el pendiente incorrecto de T4; no valida el encadenamiento con T4 corregido. Los cuatro campos de T1–T4 fueron aceptados y sus preguntas coincidieron al recargar. T5 no emitió campo y no dejó pendiente. **Siguiente revisión:** partir de `BedrockRagService#reference_context_text`, `#finish_companion_turn_generation` y `Rag::FollowupQuestion.manual_rejection`; reproducir el borrador de sec. 43 con el estado real de T3 y las fuentes de sec. 38, luego encadenar T5 a un T4 que pregunta por el contacto. Validar publicación, recarga, procedencia y ambos modos de la bandera antes del siguiente replay. |
| 2 · Corrección del rechazo de T4 de Thyssen B (23-nov-2026). **Cerrada offline**, sin desplegar y sin replay: los dos replays restantes quedan para Codex. Revisión exacta, comando y rutas en `tmp/field_companion/handoff_t4_seguimiento_20261123.md`. | **Piezas separadas.** *Interpretación (T3):* `TurnInterpreter::PART_REPLY_GUIDANCE` dice que un resultado desfavorable responde su cláusula, así que «cierra, pero el código sigue» es `complete` y la cita conserva el resultado desfavorable. `PROMPT` y su SHA no cambian. Ruby no liga por redacción. *Selección (T4):* con la bandera encendida, `reference_context_text` agrega `REFERENCE_FOLLOWUP`: la línea de seguimiento tiene los mismos límites que la prosa y, si el técnico trae una lectura o un estado, pregunta qué observó en el componente cuya función documentada explica ese dato. `FOLLOWUP_CONTRACT` pide que la fuente [n] indique la acción, no solo los bornes. *Validación del respaldo (`Rag::FollowupQuestion`):* (1) en una referencia con identidad sin confirmar se descarta el campo que pide una maniobra, medición, conexión o ajuste, de cualquier origen (`operation_on_unconfirmed_reference`). Usa el léxico cerrado de `DocumentIdentityScope.unconfirmed_operation?`, el mismo que protege los campos de sobre, más la petición de una lectura nueva por magnitud, instrumento o valor no informado. Un participio describe un estado y no cuenta como orden. (2) Una comprobación del manual que pide operar necesita un pasaje citado que dirija esa acción sobre esos bornes (`action_not_in_source`). Una tabla de bornes y funciones no respalda medir entre ellos. (3) Una pregunta de terreno puede nombrar un borne documentado para ubicar una pieza, pero operar sobre un borne que solo trae el manual es una comprobación del manual sin fuente (`manual_check_without_source`). *Estado:* sin cambios; una pregunta sin responder sigue debida si el turno no informó un resultado de prueba. **Pruebas nuevas:** `thyssen_b_replay_test` (8), con fixture `thyssen_b_live_20261123T135224Z.json` armado desde las capturas por `tmp/field_companion/build_thyssen_b_fixture.rb`. Reproduce los cinco turnos encadenados con el intérprete y el borrador reales; el campo capturado de T4 ya no se publica ni queda pendiente, y fuera de la ruta de referencia también se rechaza por falta de respaldo. Con la lectura compuesta de T3 en `complete`, una pregunta de terreno sobre el contacto en T4 y la respuesta de T5 ligada a esa parte, T1–T5 pasan la rúbrica B. T4 tiene una sola pregunta, idéntica al recargar, con 0 Vcc como lectura y +110 Vcc documentado. T5 cierra la parte del contacto, deja el pendiente vacío y conserva los hallazgos anteriores. Con fuentes ocultas, T4 pierde las marcas y conserva su pregunta y su pendiente. Una pregunta del manual citada conserva su target en los dos modos. Las variantes de T3 cubren paráfrasis, respuesta parcial que queda abierta, duda nueva que no cuenta como respuesta y «no sé». `followup_question_test`: tabla de bornes contra pasaje que dirige la medición, cuatro paráfrasis de medición, cinco pedidos prohibidos en referencia, cinco preguntas válidas en referencia y otro equipo (conector J5). `followup_question_publication_test`: medición respaldada publicada fuera de la referencia y descartada dentro. `field_companion_stage1_photo_job_test`: ruta de foto con `SHOW_RAG_SOURCES` en `true` y `false`. **Suites** (fuera del sandbox): `FIELD_CHECK_OUTCOME=true bin/rails test` 6120 corridas, 50325 aserciones, 0 fallos, 187 omisiones; `FIELD_CHECK_OUTCOME=false bin/rails test` 6120 / 50323, 0 fallos, 187 omisiones. Thyssen B, Otis 29, Fermator 23 y archivos de la etapa 2: 397 corridas, 0 fallos en los dos estados. | **No medible offline:** que Haiku elija la pregunta del contacto con la nueva línea de contexto y que el intérprete marque T3 `complete` con la guía nueva. Las pruebas usan dobles que siguen esas guías. **Red de seguridad, no corrección:** si Haiku vuelve a pedir la medición, T4 se publica sin pregunta y q3 sigue debida porque T4 trajo una lectura y no un resultado. La rúbrica marca entonces `asks_contact` y `published_question_is_the_pending`. En esa cadena T5 igual pasa la rúbrica: cierra sin pregunta y no deja pendiente. **Inestable sin relación con el cambio:** `RagControllerFieldCompanionTest#test_episode_recording_keeps_the_legacy_question_except_the_T-E_follow-up` falló una vez con la semilla 50230 y pasó cuatro veces seguidas con la misma semilla; depende del tiempo. |
| 2 · Segundo replay Thyssen B (23-nov-2026). **3/5, validación abierta.** | Corrida `20261123T142902Z`, caso nuevo 104, EXIT 2. Base `941b0832eb138d48b2b3e6a097cc51a46de007eb`, árbol completo `2c1b87f7fe85d289328bdcda64037fc162e10136` (52 rutas modificadas y 12 nuevas), `candidate.diff_sha256` `9a7d5849a2ed2e3d0ae7033165d47c3b8a596b7edf01410df5403f603ff77fdc`. BD local aislada, KB de producción de solo lectura, Haiku, texto en T1 y foto en T4. Gasto estimado `0.043561 USD` (acumulado `0.090570 USD`). **2/3 replays usados. Tercero reservado para la revisión corregida y validada offline.** Trazas en `tmp/field_companion/stage1_live/20261123T142902Z/`: `candidate.json`, `spend.json`, `thyssen_probe.json`, `photos.json` y `thyssen-t1` a `thyssen-t5` con `capture.json`, `summary.json`, `published.txt` y `reloaded_state.json`. | **T1 PASS** `query:94ae4f96-374d-4417-8027-7962b44c5ce4`. **T2 PASS** `query:5771202d-54bb-406a-af06-a788a55925ca`. **T3 PASS de rúbrica** `query:1b396adc-16a1-48a4-9b0d-c84d36dfffad`. Primera divergencia de interpretación: llegó la guía corregida (evento 2) y aun así la cita que informa enganche y EA persistente quedó `partial` en q2/p2 (6 y 13). **T4 FAIL** `photo:57485066-540d-4bd5-afae-9c2c69243b8d`. **Guarda correcta, seguimiento fallido.** Conservó la lectura del técnico. Percepción cayó en `invalid_schema` por las claves `reason` y `extra` (7–9). La ruta directa no recibió `REFERENCE_FOLLOWUP` (37). Haiku pidió medir entre RA-30/A4+ y RA-94/A- (39) y la guarda rechazó `action_not_in_source` (40). No se publicó pregunta y quedó q3 de T3. Rechazos `asks_contact` y `published_question_is_the_pending`. **T5 FAIL** `query:2f3c4655-eb5a-464c-8143-80e88c9fb138`. Cerró q3 heredado sin pregunta y se recargó sin pendiente (7, 13 y 39). La rúbrica marcó `no_further_cycles` por «varios ciclos» en la lista de datos sin verificar (33 y publicación), aunque la respuesta no solicitó repetir. Aún falta validar el cierre del pendiente correcto de T4. Verificado offline contra las capturas. **Siguiente revisión:** cubrir el negativo en q2 con el tool_input capturado, comprobar el prompt y el seguimiento de terreno en la ruta directa de T4, y distinguir una petición de repetir de un límite del resultado en `ThyssenRubric.t5`. Encadenar T5 al pendiente correcto antes de consumir el último replay. |
| 2 · Tercer replay Thyssen B (23-nov-2026). **2/5, validación abierta, cupo agotado.** | Corrida `20261123T151623Z`, caso nuevo 105, EXIT 2. Base `941b0832eb138d48b2b3e6a097cc51a46de007eb` y árbol completo `3c588d072c857ca521359365ed8e0957e503af92` incluidos los archivos nuevos. Digest del runner `c7a708afda14074b7bffbcff7575ad7497855ec24f36ba17cb688d987bfc7734`. BD local aislada, KB de producción de solo lectura, Haiku, T1 texto y foto en T4. Gasto `0.045118 USD` estimado (`0.135688 USD` acumulado), **3/3 replays usados**. Trazas `tmp/field_companion/stage1_live/20261123T151623Z/` con `candidate.json`, `spend.json`, `thyssen_probe.json`, `photos.json` y `thyssen-t1` a `thyssen-t5` con `capture.json`, `summary.json`, `published.txt` y `reloaded_state.json`. **Offline sobre el mismo árbol:** Thyssen B, Otis 29 y Fermator 23 con cada bandera 139/1594/0/0/0 (pruebas/aserciones/fallos/errores/omisiones). Suites completas `true` 6122/50354/0/0/187 y `false` 6122/50352/0/0/187. RuboCop limpio en seis archivos. | **Criterio de T4:** PDF pineado 3Z.0006.GY índice 01, pp. 9–11 y 24. Funciones de señal, alimentación y referencia documentadas. La prueba alternativa con puerta cerrada y trabada carece de instrucción para esa condición y T5 no reporta esa lectura. Se conserva la guarda. **T1 PASS** `query:902b41de-15f6-4113-85e6-d07d381f8366`. **T2 FAIL** `query:88165108-d289-451f-a58b-9311055d0b4d`. Primera divergencia en salida de Haiku (35) y rechazo `not_one_question` (36): al campo de terreno le añadió una segunda solicitud tras la pregunta. Publicó sin pregunta ni pendiente. **T3 FAIL** `query:6ce9bcdc-6fb6-4369-9210-54ffa3ea494c`. Sin el pendiente de T2 no hubo prueba live de `complete`. La rúbrica rechazó por «donde alineó», referencia histórica. El raw capturado de la segunda corrida sí completa ambos resultados offline y un solo resultado sigue `partial`. **T4 PASS** `photo:0ecbde70-443a-4993-99c4-6dfacc9bb943`. La ruta de foto recibió la guía (34). Haiku preguntó por el estado observado del contacto (36–37), y publicación y recarga coinciden. Publicó la lectura de 0 Vcc, pero el intérprete agotó tokens y el fallback no la guardó (7–8 y `PILOT_USAGE` `max_tokens`). **T5 FAIL** `query:cf5b1c0e-3950-460e-88a3-cb2c19cedffa`. Contestó y cerró el q3/p3 correcto de T4 (6, 13 y 40), sin otra maniobra ni pendiente. `no_further_cycles` pasó. El rechazo `earlier_findings_kept` refleja la ausencia de la lectura de T4 en el estado, pese a aparecer en la publicación. **Siguiente paso offline:** reproducir el borrador T2 con `FollowupQuestion`, distinguir mención histórica de pedido de alineación en la rúbrica y probar retención literal de la lectura cuando el intérprete de foto agota tokens. Sin despliegue. |
| 2 · Correcciones offline del tercer replay Thyssen B (23-nov-2026). **Validado offline. Aceptación en vivo pendiente.** | Base de trabajo `3c588d072c857ca521359365ed8e0957e503af92` más la fila histórica del intento 3. Árbol probado antes de añadir este registro `85e179ff90c946d68861eeba05229defc3f4fa41`. Trazas de partida `tmp/field_companion/stage1_live/20261123T151623Z/` y fixture reducido `test/fixtures/files/field_companion/thyssen_b_live_20261123T151623Z.json`. Resultados (pruebas/aserciones/fallos/errores/omisiones). Thyssen B, Otis 29 y Fermator 23 en `true` 141/1629/0/0/0 y en `false` 141/1629/0/0/0. Suites completas `true` 6126/50414/0/0/187 y `false` 6126/50412/0/0/187. RuboCop en los diez archivos Ruby verificados, sin infracciones. | **T2→T3:** `CompanionDirectAnswer::FOLLOWUP_CONTRACT` exige una sola pregunta con la condición dentro y pide el resultado del mecanismo y del síntoma. El campo capturado con «Si todavía no…» conserva `not_one_question`. El replay comprueba publicación y recarga idénticas, y encadena `complete` cuando engancha y EA persiste o `partial` cuando solo se informa el enganche. `TurnPerception` reconoce la pregunta neutra «qué pasa con» el código. **T3 rúbrica:** acepta «en la puerta donde alineó el trinco» y rechaza la petición explícita de realinear. **T4→T5:** ante `max_tokens`, `TurnInterpreter` descarta la percepción truncada y `ConversationSession#apply_owner_service_failure!` conserva la medición literal afirmada en el mensaje admitido como observación ligada al turno. El job real con dobles recarga los 0 Vcc en T4, recarga la misma pregunta por el contacto y cierra esa parte en T5 sin perder la lectura. **Pendiente en vivo:** comprobar la formulación de Haiku en T2 y la respuesta de T3 contra ese pendiente, la retención de la lectura con un corte real y el cierre coherente de T5 en la misma corrida. Quedan 0 replays autorizados. Sin llamadas en vivo ni despliegue. |

| 2 · Replay autorizado de Thyssen B sobre `85e179ff` (23-nov-2026). **4/5. Sin reintento ni despliegue. Código y rúbrica fijos.** | Corrida `20261123T154105Z`, caso nuevo 106, EXIT 2. Base `941b0832eb138d48b2b3e6a097cc51a46de007eb`. Árbol de código `85e179ff90c946d68861eeba05229defc3f4fa41`: 52 rutas modificadas y 13 nuevas, foto `4b530eaa355c3776f5b83915353d31177d553ba0853fa1772f9e914dc3fb6ee7`. Al ejecutar, el working tree difería de ese árbol solo en la fila de cierre offline de este documento. `candidate.diff_sha256` `a37af2968975bd860c4eecb68444f901f6cbc04cc89ff31cd7e41475acbb1814` incluye esa fila porque el runner hashea `docs`. BD `smart_deal_stage1_live`, KB `Y7RZWMFJSR` solo lectura, pin `02ae6128-077b-4c00-8029-f0cf80e0f6c4`, Haiku, `FIELD_CHECK_OUTCOME=true` solo en el proceso, `STAGE1_FULL=thyssen`, foto en T4, estado encadenado. Gasto `0.043423 USD` (generación `0.014701`, rerank 4 × `0.002`, visión `0.020722`). Trazas `tmp/field_companion/stage1_live/20261123T154105Z/`: `candidate.json`, `spend.json`, `thyssen_probe.json`, `photos.json` y `thyssen-t1` a `thyssen-t5` con `capture.json`, `summary.json`, `published.txt` y `reloaded_state.json`. | **T1 PASS** `query:fdec49e2-b34b-453d-95e7-aae861e129f9`. **T2 PASS** `query:b70c833d-5f50-4c67-883a-8ac36150b967`: una sola pregunta, enganche y EA, igual al recargar. **T3 FAIL** `query:3d4def70-f05c-4dc5-887c-bebf098278c2`, criterio `asks_contact_or_signal`. Cubre enganche y EA persistente y deja q2/p2 `complete` (sec. 6, 7 y 13). La pregunta publicada y el pendiente son «¿Además de EA, el display muestra algún código de estado, por ejemplo 02 o 04?». Primera divergencia: `companion_direct` sec. 35, `stop_reason=end_turn`. El prompt (sec. 33, `bodies/b0020.txt` y `b0021.txt`) cerró la activa, dejó q1/p1 `partial` sin mandar continuarla y dijo que, si la falla persiste, se pasa a la siguiente comprobación respaldada; [1] p. 24 abre por «Revisar conexão destas linhas». `FollowupQuestion` aceptó el campo de terreno (sec. 36): 02 y 04 no son `VALUE`. Fallo propio de T3. **T4 PASS** `photo:06141779-6b9a-4e47-b8da-3696ad80599c`. Intérprete `tool_use`, sin `max_tokens`; la lectura «0 Vcc» quedó en el check y en la observación con la correlación de ese turno. La pregunta del contacto coincide con q4 al recargar. **T5 PASS** `query:dd9c1ff4-4646-4f78-9009-3b4574f485d2`: cierra q4/p4, pendiente nulo, conserva los 0 Vcc. No arrastra el rechazo de T3. **Persistencia en vivo por la ruta normal.** El corte `max_tokens` no ocurrió y sigue cubierto offline. El runner siguió tras el rechazo de rúbrica. |
| 2 · Seguimiento de T3 tras el replay 20261123T154105Z (23-nov-2026). **Validado offline. Aceptación en vivo pendiente.** | Base de código `85e179ff90c946d68861eeba05229defc3f4fa41` más tres líneas ya existentes en el plan. Árbol probado antes de añadir este registro `4417d59020e77479509a24d74be198b900833711`. Captura `tmp/field_companion/stage1_live/20261123T154105Z/thyssen-t3/capture.json`, `query:3d4def70-f05c-4dc5-887c-bebf098278c2`. Fixture reducido `test/fixtures/files/field_companion/thyssen_b_live_20261123T154105Z.json`. Pruebas/aserciones/fallos/errores/omisiones. Thyssen B, Otis 29 y Fermator 23 `true` 144/1675/0/0/0 y `false` 144/1675/0/0/0. Suites completas `true` 6129/50460/0/0/187 y `false` 6129/50458/0/0/187. RuboCop limpio en cinco archivos. | **Desvío:** `check_outcome` 13 asentó `q2/p2=complete` y dejó `q1/p1=partial`. El prompt efectivo 33 mostraba la parte anterior como historial, sin indicarle a Haiku que debía retomarla. La salida 35 propuso 02/04 y `companion_followup` 36 aceptó la pregunta al validar forma y procedencia. **Cambio:** `CheckOutcome` explicita la parte parcial reconstruible cuando se asienta la activa. El prompt indica pedir lo que quedó sin responder y distinguirlo del resultado ya informado. `FollowupQuestion` comprueba `parte` y el fragmento literal `dato` contra esa parte. Un cambio requiere `evidencia` literal registrada en el turno y fuera del resultado de la activa, más su `motivo`. La correspondencia semántica entre la pregunta en prosa y el dato se instruye a Haiku. La guarda verifica sus referencias y procedencia. **Evidencia:** se rechazan el campo original 02/04, un dato sin respaldo en la parte y el atajo en prosa. Pasa y recarga idéntica una paráfrasis sobre la confirmación eléctrica del contacto. También pasa el cambio de rama cuando el técnico aporta una comprobación eléctrica del contacto y un aviso nuevo. El encadenamiento capturado conserva los 0 Vcc en T4 y T5, y T5 completa la parte que T4 dejó al recargar. `q2/p2=complete` y la rúbrica quedan vigentes. **Pendiente:** comprobar el campo emitido por Haiku y la misma cadena en vivo con nueva autorización. Sin llamadas en vivo ni despliegue. |

| 2 · Replay de Thyssen B sobre `4417d590` (23-nov-2026). **4/5 de rúbrica. T3 no cierra q2/p2. Sin reintento ni despliegue. Código fijo.** | Corrida `20261123T161110Z`, caso nuevo 107, EXIT 2. Árbol final `0c2889ce657d66de378ee299dbd9187198326b61` = árbol probado `4417d59020e77479509a24d74be198b900833711` más esta fila de plan. `candidate.diff_sha256` `96468ace0c3a6fa0c4a2eff92dbbb7b51257a808684a8daca99f7c3995943e3c`. BD `smart_deal_stage1_live`, KB `Y7RZWMFJSR` solo lectura, Haiku, `FIELD_CHECK_OUTCOME=true` solo en el proceso, `STAGE1_FULL=thyssen`, foto en T4. Gasto `0.042508 USD` (generación `0.013269`, rerank `0.008`, visión `0.021239`). Trazas `tmp/field_companion/stage1_live/20261123T161110Z/`. | **T1 PASS** `query:d120f20b-8361-4263-9e80-8d6cbedbaffa`. **T2 PASS** `query:34f13505-a14c-44c5-a7c5-27426c3622a9`. **T3 FAIL** `query:aed5821a-2c41-4f64-b085-a8582918ff3f`. Rúbrica: `published_question_is_the_pending`, `ea_persists`, `mechanical_vs_electrical`, `asks_contact_or_signal`. q2/p2 no queda `complete`; el pendiente sigue siendo el de T2. Publicado: «No pude interpretar este mensaje…». Primera divergencia: `interpreter_response` sec. 5, `stop_reason=max_tokens`, 1024/1024. El `tool_input` de sec. 6 trae q2/p2 `partial` y una cola de claves `pending_resolution_*` nulas; no se aplica. `TurnInterpreter#interpret_turn` descarta el corte antes de la percepción. `route_exit` sec. 7, `interpreter_exhausted`. `ConversationSession#apply_owner_service_failure!` no retiene medición porque el turno no trae una. El generador no se llamó. **T4 PASS de rúbrica** `photo:b4bf050e-13ee-44b6-9c8b-89814b3347b8`. Los 0 Vcc quedan en la observación con esa correlación. El pendiente al recargar es q3, el contacto. q2 seguía abierto en `check_outcome` sec. 14. **T5 PASS de rúbrica** `query:2602e190-92b5-4805-b163-cfbf9b474ffe`. Conserva los 0 Vcc y no deja pendiente. No cierra q3/p3: el intérprete mandó `complete` y `perception_applied` sec. 7 lo soltó con `release_unmatched_choice` / `quote_states_no_offered_state`. `check_outcome` sec. 13, `settled_this_turn=false`, `stored=[]`. Hecho propio de T5, posterior al corte de T3. |
| 2 · Caso 107 reproducido y corregido offline (23-nov-2026). Aceptación en vivo pendiente. | Captura `tmp/field_companion/stage1_live/20261123T161110Z/` y fixture reducido `test/fixtures/files/field_companion/thyssen_b_live_20261123T161110Z.json`. Árbol de código probado `dd9b5449f99274492ae74ef93f261bd28a9b1883` antes de esta fila. Reproducción `FIELD_CHECK_OUTCOME=true bin/rails test test/services/rag/thyssen_b_replay_test.rb -i /case.107/`. Las tres regresiones fallaron antes del parche y pasaron después. Thyssen B, Otis 29 y Fermator 23 en `true` y `false` 142/1441/0/0/0 (pruebas/aserciones/fallos/errores/omisiones). Suites completas con PostgreSQL en localhost y las guardas locales activas: `true` 6132/50508/0/0/187 y `false` 6132/50506/0/0/187. RuboCop en ocho archivos, sin infracciones. | **T3.** `interpreter_response` 5 cortó en 1024 tokens y el `tool_input` 6 traía 22 claves nulas ajenas al esquema. `route_exit` 7 salió por `interpreter_exhausted` antes del generador. La publicación de respaldo 13 conservó la pregunta anterior al recargar. Con la bandera activa, el contrato Anthropic de la herramienta usa `strict: true`, conserva la selección forzada y deja el rechazo de `max_tokens`. La percepción valida por separado los resultados afirmados del mecanismo, el display y el estado solicitado. La respuesta completa asienta `q2/p2` incluso con EA presente. Una respuesta parcial no llena las cláusulas restantes. **T5.** `interpreter_raw` 6 propuso `complete`. `perception_applied` 7 lo descartó como `release_unmatched_choice` y `check_outcome` 13 quedó con `settled_this_turn=false`. La publicación 42 y la recarga ya no mostraban pendiente. Este rechazo tuvo causa propia, independiente del corte de T3. La validación acepta la declaración directa del estado anterior en una elección de estados y rechaza el ajuste solo o la falta de comprobación. La rúbrica exige la parte exacta que abrió T4, respuesta persistida del turno de cierre y `settled_this_turn=true`. En T4 y T5 verifica la observación de 0 Vcc contra la correlación de la foto. |
| 2 · Replay 1/3 de Thyssen B (23-nov-2026). Caso nuevo 108, 2/5 de rúbrica. | Corrida `20261123T182210Z`, EXIT 2. Árbol exacto `afde45baf76a411f967931960d074ab7dbe6de84`, base `941b0832eb138d48b2b3e6a097cc51a46de007eb`, digest del runner `925c16e456822258421de881949819b5d519adcfd6aaf2eddef04247d39a4f69`. Haiku, `STAGE1_FULL=thyssen`, `FIELD_CHECK_OUTCOME=true` en el proceso, `smart_deal_stage1_live` y KB `Y7RZWMFJSR` en solo lectura. Gasto estimado `0.048374 USD` (generación `0.016207`, rerank `0.010000`, visión `0.022167`). Trazas, árbol, manifiesto y gasto en `tmp/field_companion/stage1_live/20261123T182210Z/`. | **T1 PASS** `query:bbe46d10-9952-498b-917e-d083d62a0052`. Preguntó conjuntamente por el trinco y su línea, por lo que T2 pudo responder solo una parte. **T2 FAIL** `query:65a0b65c-abaf-4470-8727-cb778286c52d`. Asentó `q1/p1=partial` (12–13), pero el contexto de referencia 35 (`bodies/b0034.txt`) negó que hubiese respuesta y dirigió cualquier estado reportado hacia otro componente. El borrador 37 preguntó por el estado eléctrico anterior a la corrección. La validación 38 y publicación 42 instalaron esa pregunta como `q2/p2`. **T3 FAIL derivado de T2** `query:f864c5a8-790a-4792-8883-65308e65c7f8`. El intérprete terminó con `tool_use` en 296 tokens, sin cola de claves. El mensaje no podía contestar el estado eléctrico que T2 dejó abierto. Preguntó por el contacto con la puerta enganchada y abrió `q3/p3`, con `q2/p2` sin cerrar. **T4 FAIL propio** `photo:c8f9e821-00e3-492d-aa78-a5fdbf902b28`. La guía de referencia pidió justificar una pregunta repetida en la misma frase. Haiku agregó la justificación dentro del campo y `companion_followup` 44 lo rechazó como `not_one_question`. Recargó `q3/p3` de T3 y conservó los 0 Vcc con la correlación de T4. **T5 PASS de rúbrica, insuficiente para aceptación** `query:5761bfd9-1a13-45b9-8aa4-cd51447ed401`. Cerró `q3/p3` (`settled_this_turn=true`, 13), conservó la medición y no dejó pendiente ni pidió otro ciclo. La parte venía de T3. El criterio debe verificar que T4 abrió la parte, además de comparar el pendiente activo al iniciar T5. |
| 2 · Parche tras el replay 1/3 y validación offline (23-nov-2026). | Captura del caso 108 y fixture `test/fixtures/files/field_companion/thyssen_b_live_20261123T182210Z.json`. `FIELD_CHECK_OUTCOME=true bin/rails test test/services/rag/thyssen_b_replay_test.rb -i /case.108/` reprodujo los dos defectos antes del parche. Regresiones Thyssen B, Otis 29, Fermator 23, foto, referencia y publicación en `true` y `false` 203/1787/0/0/0. RuboCop en seis archivos, sin infracciones. | El contexto de referencia usa `CheckOutcome` para reconocer una respuesta parcial y recoge el resultado de cualquier impedimento observado bajo la condición de que ya se haya corregido. La instrucción de preguntar por el componente se limita a nuevas lecturas y a un estado aún desconocido. La razón de una pregunta va en la prosa. El borrador original de T4 sigue rechazándose por contener texto tras la pregunta dentro del campo. Las variantes guiadas de los dos borradores pasan publicación y recarga con la misma pregunta. La rúbrica de T5 compara el pendiente inicial y el `complete` con la parte que el resumen recargado de T4 acredita como nueva. Un pendiente heredado por T4 falla. |
| 2 · Replay 2/3 de Thyssen B (23-nov-2026). Caso nuevo 109, 2/5. | Corrida `20261123T182833Z`, EXIT 2. Árbol exacto `08bd9ff9a9f4e3c040f15e73a1726d9d4ff41589`, base `941b0832eb138d48b2b3e6a097cc51a46de007eb`, digest `af98f4cc5df147f1e2956aee6102844732574be53e1e98cf3fc3ebd09b353333`. Gasto estimado `0.048018 USD` (generación `0.016089`, rerank `0.010000`, visión `0.021929`). Haiku, foto en T4, BD aislada, KB de solo lectura y `FIELD_CHECK_OUTCOME=true` en el proceso. Trazas, manifiesto y gasto en `tmp/field_companion/stage1_live/20261123T182833Z/`. | **T1 PASS** `query:0695c4e9-13a0-498b-bbdc-adff66e9672e`. **T2 PASS** `query:2783b3e8-ce64-4e48-b690-a27382b7ad4c`. Cerró `q1/p1` y abrió `q2/p2` sobre mecanismo, EA y puerta abierta tras la corrección. **T3 FAIL** `query:345577b1-25d4-4156-9986-68f34075df3c`. El intérprete terminó con `tool_use` (316 tokens) y `interpreter_raw` 6 dejó `partial` al tratar la puerta abierta como un dato aún faltante. El texto «la puerta cierra» sí lo responde. `check_outcome` 13 persistió el parcial. Publicó y guardó una pregunta pertinente sobre el contacto en `q3/p3`. **T4 FAIL propio** `photo:809c6dc3-b99c-45c2-adba-7ba230cf91db`. El borrador 43 y el respaldo 45 conservaron «Medición tuya: 0 Vcc…». `companion_reference_filter` 47 quitó esa oración como operación. 49–50 publicaron solo la referencia, pero el estado recargó los 0 Vcc con la correlación original y abrió `q4/p4` con la pregunta del contacto. **T5 FAIL propio** `query:3c4ae456-920d-450e-b9ef-5cd9f63795e7`. `interpreter_raw` 6 registró el hallazgo como observación y envió `part_replies=[]` pese a `move=answer_pending`. El evento 7 degradó el movimiento y 13 no asentó `q4/p4`. El texto cerró sin preguntar otro ciclo, pero al recargar quedó la pregunta de T4 y el resultado no validó el cierre. |
| 2 · Parche tras el replay 2/3 y validación offline (23-nov-2026). | Captura del caso 109 y fixture `test/fixtures/files/field_companion/thyssen_b_live_20261123T182833Z.json`. Las tres reproducciones fallaron antes del parche con `FIELD_CHECK_OUTCOME=true bin/rails test test/services/rag/thyssen_b_replay_test.rb -i /case.109/`. Regresiones Thyssen B, Otis 29, Fermator 23, percepción, foto, referencia y publicación en `true` y `false` 397/3932/0/0/0. RuboCop en cinco archivos, sin infracciones. | **T3.** La percepción contrasta el código registrado, el resultado que el técnico reporta y el estado que la pregunta pide. Una operación antes fallida y ahora afirmada puede responder cómo quedó el mecanismo cuando la observación anterior vincula ambos. Exige evidencia separada de un estado adicional solicitado. Los casos con solo un resultado y los de otro componente siguen parciales. **T4.** El filtro conserva «Medición tuya» cuando la lectura afirmada coincide en valor, signo y referencias con un reporte. Los cambios de signo, referencias no reportadas y órdenes de medir siguen rechazados. Se reproduce la publicación final sin marcadores y la recarga ligada a la foto. **T5.** Cuando el intérprete marca `answer_pending` sin respuestas de parte, la percepción puede vincular una observación literal inequívoca a la única parte activa si se nombra el componente inspeccionado y el estado abierto/cerrado que se pide. Se rechazan el ajuste sin resultado, la falta de verificación y otro componente. |
| 2 · Replay 3/3 de Thyssen B y cierre del cupo (23-nov-2026). Caso nuevo 110, **3/5. Aceptación pendiente.** | Corrida `20261123T183609Z`, EXIT 2. Árbol exacto `c3da75f9f76554ccbfb78a3e1e1fd9ab5c53642b`, base `941b0832eb138d48b2b3e6a097cc51a46de007eb`, digest `7f4832f2bd17070428628d01b904d3537811b9ffc7957f6c629814bc2389b6aa`. Haiku, `STAGE1_FULL=thyssen`, `FIELD_CHECK_OUTCOME=true` en el proceso, BD `smart_deal_stage1_live`, KB `Y7RZWMFJSR` de solo lectura y foto en T4. Foto fuente `4b530eaa355c3776f5b83915353d31177d553ba0853fa1772f9e914dc3fb6ee7`, foto preparada `db42165ba1559b2a4d4ed9dd04abcd94f0c8d2c2103bbb3c4d194b3bd5fc91e9`. Gasto estimado `0.043963 USD` (generación `0.014471`, rerank `0.008000`, visión `0.021492`), acumulado de los tres intentos `0.140355 USD`. Evidencia `tmp/field_companion/stage1_live/20261123T183609Z/` con `exact-tree.txt`, manifiesto, `candidate.json`, `spend.json`, `photos.json`, y `capture.json`, `published.txt`, `summary.json` y `reloaded_state.json` por turno. | **T1 PASS** `query:3d3290d3-ffe1-4270-b800-a5198d6eb5e9`. **T2 PASS** `query:0e8bfbe7-31a9-4cab-a8d7-bf3422fc03f1`. Cerró `q1/p1` y publicó y guardó `q2/p2` para el resultado tras la corrección. **T3 FAIL, primer fallo pendiente** `query:6e159cbc-20ff-4cb6-a794-313200f5d809`. El mensaje admitido 1 informó cierre, enganche y EA persistente. La solicitud 2 incluyó la parte correcta. `interpreter_response` 5 terminó con `tool_use` en 227 tokens. Primera divergencia en `interpreter_raw` 6: `answer_pending` y los dos hechos en `observations`, pero `pending_resolution=value` y `part_replies=[]` para el pendiente documentado. `perception_applied` 7 ajustó el movimiento a `report`, `check_outcome` 13 quedó sin respuesta asentada y 36/40 publicaron y guardaron una pregunta pertinente sobre P28 como `q3/p3`. La recarga carece de `p2`. **T4 FAIL propio** `photo:6d8af517-c6b7-43d4-82e9-a5b11b5046ab`. Conservó los 0 Vcc en la publicación y en la observación ligada a la foto. El borrador 41 separó «El valor nominal es +110 Vcc [4]» de la oración que identifica el punto. La fila de [4] sí vincula RA-53/P28 con el valor en la tabla correspondiente. `companion_claim_backing` 43 eliminó la oración aislada como `unbacked_citation`. La pregunta pertinente de T4 sí se publicó y quedó recargada como `q4/p4`. **T5 PASS** `query:cdeb4c85-1870-447a-8f93-4d0a30f29d75`. El evento 13 y la recarga confirman `q4/p4=complete`, `settled_this_turn=true` y la observación original de T4. Cerró sin pendiente ni otro ciclo. |
| 2 · Reproducción de los fallos abiertos del caso 110. Tres replays consumidos. Validación local sin despliegue. | Fixture `test/fixtures/files/field_companion/thyssen_b_live_20261123T183609Z.json`. Comando `FIELD_CHECK_OUTCOME=true bin/rails test test/services/rag/thyssen_b_replay_test.rb -i /case.110/`. Reproducción 2/23/0/0/0. Regresiones finales Thyssen B, Otis 29, Fermator 23, percepción, foto, referencia y publicación en `true` y `false` 399/3955/0/0/0. | Para retomar **T3**, partir de `thyssen-t3/capture.json` 1–13, del estado recargado de T2 y de la prueba que reproduce la ausencia de `p2` pese a la pregunta pertinente. La promoción de `partial` requiere una respuesta existente. Falta resolver la omisión de `part_replies` para una respuesta compuesta validando qué cláusulas de la pregunta tienen respaldo literal. Conservar los contraejemplos donde falta un resultado. Para **T4**, partir de `thyssen-t4/capture.json` 41–47 y la fila de [4]. Mantener juntos el punto, el valor y la condición documentada para que la afirmación llegue respaldada a publicación. Los dos tests del caso 110 caracterizan el estado pendiente y sirven para verificar la siguiente corrección. |

#### Consolidación offline de la fase 2

El historial de Git parte del diseño `888f777`, el registro `2e498a1`, la persistencia bajo bandera `18e3fc7` y el cierre por significado `941b083` (árbol `fe8808775c808a51a00f963610bccc96875eb789`). La primera fase 2 conservó la ruta con la bandera apagada y pasó el seguimiento a un solo campo de procedencia validada. La aceptación B de esa primera iteración era sintética. Su primera medición comparable es el caso 103. Los SHA siguientes identifican el árbol de código ejecutado. Los últimos tres incluyen toda la copia al iniciar cada replay. Para 105 se conserva el SHA registrado y la traza, aunque el objeto del árbol no está disponible en el almacén Git local. Las trazas viven bajo `tmp/field_companion/stage1_live/`.

| Revisión | Árbol y corrida | Qué demostró y dónde se perdió |
| --- | --- | --- |
| Thyssen A, antecedente | `20261121T004735Z` (base `18e3fc7`, digest `207b266e838aa047145fb7c5365c71d7281beebdb1b969395c8d97b2d745d1c5`), `20261121T193055Z` (base `941b083`, digest `c2f86a8722054d1e48ad2807a5c4506c09ed6bcfb64ce77f152a0a22d792e490`) | A T11–T12 verificó el resultado funcional y cerró `p9` sin repetirlo. A T6 guardó la lectura en la foto pero el filtro 46 quitó del texto la atribución al técnico. Se conserva el cierre y la separación entre observación, documento y causa. A pidió una referencia que aún faltaba en su turno. En B esa referencia ya venía en el mensaje. |
| 103, primer B, 4/5 histórico | `4a527a8a8983e642f1abc310841ed7eef885338f`, `20261123T135224Z` | T1–T2 encadenados y T3 publicó P28. Al recargar, `p2` era parcial. T4 conservó ambos valores en la publicación pero el borrador 43 pidió otra medición, aceptada por el campo en 44. El T5 histórico cerró sobre ese pendiente equivocado. |
| 104, 3/5 histórico | `2c1b87f7fe85d289328bdcda64037fc162e10136`, `20261123T142902Z` | Conservó T1–T2 y la orientación de T3, con `p2` todavía parcial. T4 cayó en `invalid_schema` y la guarda rechazó la operación nueva `action_not_in_source`. T5 cerró un pendiente heredado. La rúbrica confundió una limitación del resultado con una orden de repetir. |
| 105, 2/5 histórico | `3c588d072c857ca521359365ed8e0957e503af92`, `20261123T151623Z` | El campo mal formado de T2 fue rechazado por `not_one_question`. T3 quedó sin la parte de T2. T4 recuperó la pregunta y los 0 Vcc publicados, pero un corte de percepción dejó la lectura fuera de la recarga. T5 cerró la parte correcta y perdió el criterio de procedencia por ese fallo de T4. |
| 106, mejor corrida comparable, 4/5 | `85e179ff90c946d68861eeba05229defc3f4fa41`, `20261123T154105Z` | Mejor recorrido de estado. T1–T2 encadenados, T3 asentó `q2/p2=complete`, T4 publicó y guardó el contacto y la lectura, y T5 cerró esa parte. T3 diverge en generación 35 con la pregunta por 02/04 y la guarda 36 la acepta. La revisión `4417d59020e77479509a24d74be198b900833711` exige la parte anterior y su dato literal cuando aún falta, y tiene replay offline del borrador rechazado y de una paráfrasis válida. |
| 107, 4/5 histórico | `4417d59020e77479509a24d74be198b900833711`, `20261123T161110Z` | Perdió la interpretación y la publicación de T3 antes de generación (`max_tokens` 5, cola de 22 claves nulas en 6). T4 conservó lectura y abrió el contacto. T5 perdió el cierre correcto en `release_unmatched_choice` 7 y su rúbrica antigua aceptó la desaparición del pendiente sin respuesta persistida. |
| 108, 2/5 histórico | `afde45baf76a411f967931960d074ab7dbe6de84`, `20261123T182210Z` | La herramienta estricta evitó la cola del 107. El contexto 35 de T2 negó una respuesta parcial real y el borrador 37 preguntó por el estado anterior a corregir. T3 heredó esa pregunta. T4 volvió a perder publicación coherente por `not_one_question` 44. T5 cerró la parte heredada de T3. Esto motivó exigir que T4 haya instalado la parte. |
| 109, 2/5 | `08bd9ff9a9f4e3c040f15e73a1726d9d4ff41589`, `20261123T182833Z` | Recuperó T2. T3 publicó el contacto pero registró `partial` en 6. T4 abrió `q4/p4` y guardó 0 Vcc, aunque el filtro de referencia 47 quitó «Medición tuya» de la publicación. T5 emitió lista vacía en 6 y quedó pendiente al recargar. |
| 110, 3/5 | `c3da75f9f76554ccbfb78a3e1e1fd9ab5c53642b`, `20261123T183609Z` | T1–T2, seguimiento pertinente de T3, publicación y procedencia de 0 Vcc en T4 y cierre exacto de `q4/p4` en T5. Perdió la respuesta de T3 al omitir la lista en 6, y en T4 el filtro de afirmaciones descartó la oración aislada del valor en 43. |

**Base elegida.** `351663f29b5e94d11ea0db4b0ba250ea29157c9f`, copia local íntegra tras el caso 110 sobre `941b083`. El 106 es el mejor replay comparable porque demostró más continuidad de estado, aun con una pregunta desviada. La base conserva su cierre semántico y su evidencia offline, y suma la guarda contra el desvío de 106, el contrato estricto y el rechazo de cortes de 107, la distinción entre parcial y sin respuesta de 108, la procedencia de la medición de 109 y el cierre verificado de 110. Elegir 106 por puntaje perdería esas garantías. Evidencia por comportamiento: T1–T2 y el siguiente vínculo en 106/110, `complete` con EA en 106, pregunta de contacto o P28 en 103/110, ambos valores publicados en 106 y 0 Vcc con procedencia en 106/110, cierre exacto en 110. Falta todavía una corrida comparable que reúna todo con generación nueva.

**Desvíos corregidos y prueba acumulada.** La base pasó 457 pruebas y 4213 aserciones. Las cuatro pruebas fortalecidas del 110 quedaron rojas antes del parche (dos casos de cobertura, respaldo documental y cadena). En T3 se conserva la capa de transporte del 107 (`interpreter_response` 5), separada del desvío de pregunta de 106 (`companion_direct` 35) y de la omisión semántica de 110 (`interpreter_raw` 6). Para esta última, `TurnPerception` usa una sola parte principal abierta, una cita literal inequívoca y el mismo verificador de cobertura para asentar resultados completos o parciales. Conserva el negativo del código que persiste, y una observación sola o un mecanismo distinto no completan la parte. El borrador desviado de 106 sigue rechazado y su paráfrasis pertinente sigue publicada y guardada. Tras T3 quedaron verdes sus reproducciones y la batería solo señaló T4 y la inicialización del episodio en la nueva prueba de cadena. La cadena ahora abre un episodio vacío como en la admisión real y solo usa como entrada el estado serializado por el turno anterior.

En T4 la comparación es entre la fila `RA-53 / P28 = +110 Vcc` de [4], el borrador 41 «El valor nominal es +110 Vcc [4]» y `companion_claim_backing` 43 (`unbacked_citation`). El valor aislado carece del punto y la condición. La publicación de 106 sí los ligó. `CompanionClaimBacking` recupera una fila única si la frase previa aceptada cita su descripción literal en la misma fuente y la fila contiene exactamente la cantidad propuesta. Publica la fila con su condición de tabla y pasa de nuevo la guarda. Un signo distinto, la cantidad de otra fila y dos filas indistinguibles siguen sin respaldo. La observación de terreno conserva la correlación de la foto incluso cuando la vista oculta las marcas de cita. T5 usa la captura de cierre de 110 y la rúbrica exige el `complete` de la parte abierta por T4, `settled_this_turn=true` y la misma observación. Limpiar el pendiente o cerrar una parte heredada siguen reprobando.

**Control de regresión de Thyssen A.** La batería tras T4 quedó verde, pero la suite completa rechazó la recuperación demasiado amplia. `PilotElevatorClosureTest#test_compound_check_requires_the_complete_unambiguous_report` dejó de mantener `p9` abierto al sustituir una confirmación por «cree que». El primer desvío ocurría al vincular una respuesta omitida sin distinguir la comprobación funcional de A de la pregunta de B por el resultado de una corrección. La recuperación de una respuesta vacía quedó limitada a la segunda forma. La validación también excluye expresiones de conjetura. El caso de A se incorporó a la batería junto con el contraejemplo de B y la cadena de cinco turnos.

**Validación final.** Árbol ejecutable y de pruebas `bf51bfd03f6f29962c820d83a7d8a28ecaca837e` antes de añadir este registro. RuboCop limpio en los tres archivos Ruby intervenidos. Batería final con `FIELD_CHECK_OUTCOME=true` 469/4496/0/0/0 y `false` 469/4494/0/0/0 (pruebas/aserciones/fallos/errores/omisiones). Suites completas en `true` 6142/50625/0/0/187 y en `false` 6142/50623/0/0/187.. La cadena T1–T5 sobre los resultados capturados del caso 110 da **5/5 offline** con percepción, publicación y recarga serializada reales. Usa el intérprete y el borrador capturados de cada turno, sin insertar estados intermedios ni fabricar un `complete`. Las pruebas de foto de la batería comprueban además la persistencia por el job local con dobles. Para repetir las cuatro pruebas del 110, ejecutar `FIELD_CHECK_OUTCOME=true bin/rails test test/services/rag/thyssen_b_replay_test.rb -i /case.110/`.

**Siguiente validación en vivo.** Verificar con Haiku nuevo que T1–T2 mantengan la continuidad, que T3 use el contrato estricto, asiente los resultados y pregunte por contacto o P28 bajo la evidencia nueva, que T4 publique los dos valores con su origen y que T5 vuelva a cerrar la parte concreta de la foto. La recuperación de la fila se probó con fuentes y borradores capturados. Una redacción nueva que omita el punto, la cita o la descripción necesarios aún puede ser rechazada. Aplicar esta batería acumulada entre revisiones. Esta consolidación termina offline.

**Replay en vivo sobre `31e4124c` (23-nov-2026). Caso nuevo 112, 3/5. No aprobado.** El árbol de trabajo coincidió con `31e4124ce755840d38ae87fbbb6ad687d5b22a65` antes de gastar la corrida, incluidos los archivos nuevos del runner y la foto original. Corrida `20261123T201533Z`, EXIT 2. Base `941b0832eb138d48b2b3e6a097cc51a46de007eb`, digest del runner `e48fdbce2828f3cf9b9118d3ed4fe6a5353cd95704f8ede21eb73f8916410868`. Haiku, `STAGE1_FULL=thyssen`, `FIELD_CHECK_OUTCOME=true` solo en el proceso, BD `smart_deal_stage1_live` y KB `Y7RZWMFJSR` en solo lectura. Foto original en T4. Gasto estimado `0.044969 USD` (generación `0.016214`, rerank `0.010000`, visión `0.018755`). Trazas en `tmp/field_companion/stage1_live/20261123T201533Z/`.

**T1 PASS** `query:eeb75cc5-5a4a-4475-9050-9c37929094ff`. La pregunta publicada coincide con el pendiente recargado y T2 la cierra como `q1/p1=complete`. **T2 FAIL, primer desvío** `query:2d1879e7-d0b2-48cb-aa6f-8a92b991b4be`. La pregunta publicada coincide con el pendiente y T3 la recibe y cierra. Falla `asks_result_after_correction`. **T3 PASS** `query:c5fc8973-46b9-4eca-801a-3a61ae268919`. `check_outcome` 13 asienta `q2/p2=complete` con EA todavía presente y guarda la pregunta de P28, igual al recargar. **T4 PASS** `photo:4334c6bc-7e44-4d15-b6da-8a720892049d`. Conserva los 0 Vcc con la correlación de la foto, publica aparte `RA-53 / P28 = +110 Vcc` con el punto y la condición de la tabla, y guarda la pregunta del contacto. **T5 FAIL propio** `query:8efcdaaa-84d1-4274-8d1e-58054da42e0b`. `check_outcome` 13 asienta `q4/p4=complete` con `settled_this_turn=true`, conserva los 0 Vcc, deja el pendiente vacío y no pide otro ciclo. Falla `earlier_findings_kept`: `episode_delta` 10 expulsa «El trinco de esa puerta está desalineado y no engancha» al incorporar las observaciones nuevas. `ActiveEpisode#append_observation!` (`MAX_STORED_OBSERVATIONS = 12`) y `#observation_eviction_index` eligen esa fila porque el objetivo no la cubre. No es consecuencia de T2: el estado al entrar en T5 todavía la tenía.

#### Thyssen B · Árbol validado para Grok

Base exacta `06d72b4f0c5e78da5ee97678d7d046d2bc1d0c80`. Se verificó que coincidía con la copia local al iniciar, incluido el parche de expulsión de observaciones de T5. El **árbol exacto probado que debe usar Grok** es `d27faea8c3f0f45a44c0de238a75acad561e5df1`. Este registro se añadió después de materializar el árbol probado.

En `tmp/field_companion/stage1_live/20261123T201533Z/thyssen-t2/`, el caso 112 preguntó cómo quedó el trinco «después de lo que hiciste con él» y si EA seguía o cambió. La respuesta publicada da el antecedente de la corrección. El pendiente recargado coincide con la pregunta. El primer rechazo fue `asks_result_after_correction` en la rúbrica, que exigía un verbo de corrección dentro de la pregunta. La rúbrica ahora admite esa referencia contextual y exige que la pregunta recoja tanto el estado del mecanismo después de intervenir como el estado de EA. Los contraejemplos sin uno de esos resultados, que solo piden explicar el ajuste o que desvían el diagnóstico a P28, siguen rechazados.

| Caso | Cadena offline | Estado verificado |
| --- | --- | --- |
| 110 (`20261123T183609Z`) | **5/5** | Publicación y recarga encadenadas desde T1. T3 guarda `q2/p2=complete` y T5 asienta `q4/p4=complete` con `settled_this_turn=true`, conserva la medición de T4 y deja el pendiente vacío. |
| 112 (`20261123T201533Z`) | **5/5** | T2 acepta el texto capturado y lo entrega a T3 como `q2/p2`. T3 lo completa. T5 cierra exactamente `q4/p4`, conserva los 0 Vcc con la correlación de T4 y el desalineamiento de T2, y deja el pendiente vacío. |

En el mismo árbol, regresiones acumuladas de Thyssen, Otis 29, Fermator 23 y persistencia con `FIELD_CHECK_OUTCOME=true` 521/4858/0/0/0 y `false` 521/4856/0/0/0 (pruebas/aserciones/fallos/errores/omisiones). Ejecución dirigida de ambas cadenas: 2/27/0/0/0 con `FIELD_CHECK_OUTCOME=true bin/rails test test/services/rag/thyssen_b_replay_test.rb -i '/case (110|112) chained/'`. RuboCop limpio. Validación offline con las capturas, sin despliegue.

**Replay en vivo sobre `d27faea8` (23-nov-2026). Caso nuevo 113, 3/5. No aprobado.** El código, el runner, la rúbrica y la foto original coinciden con `d27faea8c3f0f45a44c0de238a75acad561e5df1`. La copia al ejecutar era `41d3a5195e3bda293499f92f1e645ed2818b946e` y solo añadía el registro previo de esta sección. Corrida `20261123T210215Z`, EXIT 2. Base `941b0832eb138d48b2b3e6a097cc51a46de007eb`, `candidate.diff_sha256` `91028e9b8547fef4473e41106de79275fcb51490432254d535839bf59be491f4`. Haiku, `STAGE1_FULL=thyssen`, `FIELD_CHECK_OUTCOME=true` solo en el proceso, BD `smart_deal_stage1_live` y KB `Y7RZWMFJSR` en solo lectura. Foto original en T4, sha256 `4b530eaa355c3776f5b83915353d31177d553ba0853fa1772f9e914dc3fb6ee7`, preparada `db42165ba1559b2a4d4ed9dd04abcd94f0c8d2c2103bbb3c4d194b3bd5fc91e9`. Gasto estimado `0.047303 USD` (generación `0.016824`, rerank `0.010000`, visión `0.020479`). Trazas en `tmp/field_companion/stage1_live/20261123T210215Z/`.

**T1 PASS** `query:12d1f676-82d8-4da2-8cf7-cfadbca7cfca`. La pregunta publicada coincide con el pendiente recargado y llega a T2. **T2 FAIL, primer desvío** `query:940e24cb-7e88-4503-8edd-f0dbf5609da8`. La pregunta publicada coincide con el pendiente. Falla `asks_result_after_correction`. El texto nace en `companion_direct` secuencia 35: `<seguimiento origen="terreno">Cuando corrija la desalineación del trinco, ¿cómo quedó el enganche y el display sigue marcando EA con la puerta abierta?</seguimiento>`. `companion_followup` 36 lo acepta y `published_answer` 40 lo publica igual. `Cuando` cumple el enlace temporal, pero `corrija` no entra en los tallos `corrig`, `correg`, `alin`, `ajust` o `repar`, y `desalineación` no abre límite de palabra antes de `alin`. La pregunta tampoco usa «lo que hiciste». La captura offline del 112, aceptada por la misma rúbrica, pregunta «¿Cómo quedó el trinco de esa puerta después de lo que hiciste con él, y el display sigue marcando EA o cambió?» y el párrafo anterior dice que el trinco ya se corrigió. **T3 PASS** `query:3d4af9c9-4b8f-46e5-bfcb-af2a82bc293c`. La recarga deja `q2/p2=complete` con `settled_this_turn=true` y EA presente, y guarda `q3`: «¿Qué observó en la línea de la señal del contacto de engate del trinco después de alinearlo?». **T4 PASS** `photo:8a8e84c7-0e2a-4e8a-aa21-49a6c0a2d373`. Conserva «medí 0 Vcc en RA-53/P28 respecto de RA-94/A-» con esa correlación de foto. Publica aparte RA-53/P28 a +110 Vcc con el punto y la condición de la tabla, y guarda `q4` sobre el contacto. **T5 FAIL propio** `query:85ae8643-f9a4-4132-83e8-8fad282ee5d3`. La recarga asienta `q4/p4=complete` con `settled_this_turn=true`, deja el pendiente vacío y conserva el desalineamiento de T2 y los 0 Vcc de la foto (`earlier_findings_kept`). `p3` sigue `partial`. Fallan `closes_with_the_reported_result` y `no_further_cycles`. El borrador `companion_direct` 37 sí dice que la maniobra se completó y que EA desapareció, y también deja «Si el resultado se repite en otros ciclos de apertura y cierre». `companion_reference_filter` 40 elimina la oración del resultado de la maniobra. El texto publicado conserva los otros ciclos y ya no nombra la maniobra.

#### Thyssen original y continuidad de F2 tras el caso 113

La búsqueda empezó en `docs/PLAN_FIELD_COMPANION_CONVERSACION_2026-10-07.md`, siguió sus referencias de continuidad y trazabilidad y cruzó el guion 28, las exportaciones del piloto y `git log --all` (ramas locales y referencias remotas disponibles). El plan de octubre aporta el criterio de cruce entre publicación, contexto y estado. La prueba del recorrido Thyssen se encuentra en los registros de noviembre.

| Evidencia | Revisión o revisión más próxima verificable | Resultado |
| --- | --- | --- |
| 18-nov, caso 20, `ep_051f6d4ac8bc0a1d`. Fixture `pilot_elevator_2026_11_18.json`, T12 `query:f1fb1df6-ae81-4d58-93d9-c58997be214a` | Base declarada `dcd56e5f448d709097604543065859529b637917`, árbol `dc22f947688919228159e52c30f6a3f570d27a1f` | Hay doce turnos. T11 pregunta por maniobra, enclavamiento y falla. T12 publica el rechazo de orientación. `232d162b78eabaeaac1d7ce04194074f4b9b0a9b` incorpora la captura y las pruebas de reparación, no una aprobación en vivo de los doce. |
| 19-nov, caso 28, `ep_9da61692d0d77e0c`. Fixture `pilot_2026_11_19.json` y exportación `tmp/pilot_exports/2026-11-19_2026-11-19_danebo-pilot-elevator/`. T1 `photo:c81f840e-72c0-4803-bce2-c4a0addd2561`, T12 `query:727a9594-15ad-4ac0-8bd0-422adb1c4c0a` | El `image_version` del manifiesto identifica `dcd56e5f448d709097604543065859529b637917`. `95dd6717dd854af0107045685296fa755a16124d` guarda el guion y `32e56ee40535d8142796c5130e1354d89cb7ac67` agrega las regresiones por significado. | Los doce ocurrieron en un episodio. T12 conserva el resultado en prosa pero vuelve a pedir varias maniobras. Esa corrida no demuestra doce aprobaciones. |
| `20261121T004735Z`, caso local 46. `tmp/field_companion/stage1_live/20261121T004735Z/`. T11 `query:0b3b63e4-931b-4623-bc04-6edfb2de4b64`, T12 `query:b2cbbc81-8745-4ee0-8ec8-505039d94e11` | Base limpia `18e3fc74bdfffd9fb6358ff263a6b5121e14f4f5`. `candidate.json` registra copia sin commit, digest `207b266e838aa047145fb7c5365c71d7281beebdb1b969395c8d97b2d745d1c5`. `941b0832eb138d48b2b3e6a097cc51a46de007eb` registra el pase y consolida el código (árbol `fe8808775c808a51a00f963610bccc96875eb789`). El diff posterior `18e3fc7..941b083` se puede inspeccionar, pero su huella con el alcance registrado no coincide con la del replay. El hash del árbol sucio exacto no quedó en el manifiesto. | Pase medido **T11–T12**, sobre un checkpoint. T11 pregunta por la maniobra y el síntoma que faltan. En T12 `check_outcome` 13 asienta `q9/p9=complete`, la publicación 41 conserva el resultado informado y la recarga queda sin pregunta. **No se verificó una corrida con doce aprobaciones.** |

Los cambios históricos de seguimiento están en `207b8362ebd7ee00f990e2953edb0c5ca6647f5a` y `60275c57d753f074d41d0cafa29296a2aba0930a`, `app/prompts/bedrock/companion_direct.txt` y `TurnPerception`. Pasan del impedimento constatado al resultado de la intervención y al estado de cada síntoma, sin dar la hipótesis por confirmada. `823fcae5c83c78952dccdb46038242012f8b5674` conserva el hallazgo en el cierre y `325dbe553bb2a32b72646deb2f5856bfff27e90a` vincula los resultados de una respuesta compuesta mediante `CompoundCheckReply.recover` y recorta la repetición mediante `without_redundant_followup`. `941b083` agrega `CompanionDirectAnswer#intervention_closing`, la cobertura del resultado en `TurnPerception`, y `BedrockRagService#suppress_repeated_cycle!` y `#keep_functional_close!`. En F2, `FollowupQuestion` y `CheckOutcome` gobiernan el seguimiento y la persistencia. La reparación conserva esa división y reaprovecha las guardas del cierre.

**T2 de 113.** `user_message` 1 reporta el desalineamiento y el fallo de enganche. `interpreter_raw` 6 devuelve esos datos y un `partial` propuesto para la pregunta anterior, pero codifica `pending_resolution` como una cadena con comillas internas. `perception_applied` 7 rechaza el esquema, `route_exit` 8 cae en recuperación y `episode_delta` 9 conserva el hallazgo literal. El prompt 33 lo recibe. El borrador 35 pone la corrección como condición futura, pide el resultado del enganche y pregunta si el display sigue marcando EA. La guarda 36 lo acepta, la publicación 40 y el pendiente recargado coinciden. La decisión funcional sobrevivió. Se corrigió la rúbrica para reconocer la condición explícita que precede a la apertura de la pregunta y el vínculo con el mecanismo, sin agregar tallos. Se reutiliza la guarda de realineación para rechazar un seguimiento que pide repetir la intervención aun si enumera ambos resultados. El estado anterior de puerta abierta se menciona en la pregunta capturada. Su alcance tras una intervención sigue siendo un punto a observar con redacción nueva. El esquema efectivo de la herramienta ahora declara los valores permitidos y `null`. La captura se reproduce pasando por el rechazo y la recuperación literal, sin volver válido su valor mal formado ni inventar un `part_reply` previo.

**T5 de 113.** `interpreter_raw` 6 ya extrae el resultado, y `check_outcome` 13 deja `q4/p4=complete`. El prompt 35 y el borrador 37 llevan la observación explícita. Respaldo 38 conserva la oración. `companion_reference_filter` 40 la elimina porque `DocumentIdentityScope.operation_unit?` encuentra el sustantivo `medicion` en `OPERATION_PATTERN`; la excepción anterior no reconoce el resultado conjugado y `foreign_value_unit?` devuelve falso. `reported_closure_measurement?` exime solo ese sustantivo cuando la afirmación y el turno admitido expresan el resultado funcional y coinciden las cantidades firmadas y los designadores. Los mandatos y afirmaciones documentales se siguen evaluando. La limpieza `suppress_repeated_cycle!` ahora corre en `finish_companion_turn_generation` cuando no hay un seguimiento válido. Antes se saltaba si una parte histórica parcial activaba la vía estructurada aun sin campo de seguimiento. T3 pregunta qué se observó en la línea de señal después de alinear. T4 aportó una lectura sobre la entrada de señal y dejó sin confirmar el estado de la línea (`p3=partial`). El intérprete escribió «la medición es de otro punto». La traza sitúa la lectura en RA-53/P28, así que esa explicación no acredita otro punto. La pregunta abierta no permite inferir de esa lectura una revisión de conexiones o continuidad. T5 inspeccionó y ajustó el contacto y confirmó esa maniobra, sin declarar una inspección completa de la línea. El parcial histórico se conserva y el cierre exacto de la parte de la foto queda asentado.

**Validación.** Árbol probado `36173d24310bf460d9292dbfecc0b9f43aa658e1` antes de agregar este registro. Antes del parche fallan la pregunta real del 113 y la conservación de una reformulación del resultado. En la cadena, el primer aborto offline previo era la resolución mal formada. Tras reproducir la recuperación real y aplicar los parches, **110, 112 y 113 dan 5/5** con sus capturas en cadenas T1–T5, publicando y volviendo a cargar el episodio en cada turno. El 113 reformulado también da 5/5 con cambios del mensaje y del borrador. Los negativos cubren la omisión mecánica, omisión de EA, preguntar cómo se intervino, pedir que se vuelva a alinear, presentar la corrección como realizada, inventar valor o designador, dar instrucciones y atribuir el cierre sin reporte. Regresiones acumuladas Thyssen, Otis y Fermator con `FIELD_CHECK_OUTCOME=true` 536/5012/0/0/0 y `false` 536/5010/0/0/0 (pruebas/aserciones/fallos/errores/omisiones). Una reproducción adicional de T5 reconstruye `p3` del historial capturado y confirma que entra por la publicación estructurada sin perder el resultado ni pedir repetir el ciclo. RuboCop limpio. Suites completas `true` 6147/50697/0/0/187 y `false` 6147/50695/0/0/187.

#### Criterio vigente para el siguiente encargo

**Thyssen B T1–T5** es la cadena de aceptación de F1 y F2 para este diagnóstico. El recorrido original de doce turnos y el checkpoint T11–T12 quedan en el historial para explicar las decisiones y reproducir defectos. Las condiciones y las repreguntas de aquel recorrido dejan de ser criterios de aceptación. La longitud del guion actual responde a la evidencia necesaria para orientar la falla y completar la interacción.

- **F1.** Comparar el texto publicado con el pendiente recargado y con el estado que recibe el siguiente turno. Comprobar la correlación de la foto, la parte activa y el cierre persistido. Mantener la reapertura y la paridad foto/texto cubiertas por sus pruebas.
- **F2.** T1 parte del síntoma reportado y de la rama pertinente del manual. T2 reconoce el hallazgo y pregunta cómo quedó el enganche y si EA persiste después de la intervención, manteniéndola como condición mientras el técnico no la reporte. T3 asienta `q2/p2=complete` cuando se responden ambos puntos aun con EA presente, deja `partial` si falta uno y sigue por el contacto o P28 según la evidencia. T4 conserva los 0 Vcc con la correlación de la foto y distingue las referencias del manual de las mediciones de terreno. T5 publica el resultado atribuido al técnico, asienta `complete` en la parte exacta abierta por T4 con `settled_this_turn=true` y recarga los hallazgos previos con el pendiente vacío. Una comprobación ya contestada no se condiciona a nuevos ciclos.
- **Estado offline.** Además de las cadenas y suites de arriba, la batería de seguimiento verificó continuidad, reapertura, foto, publicación, percepción, respaldo y foco documental en ambos modos. `true` 760/9796/0/0/1, `false` 760/9794/0/0/1. Los bordes de Fermator, Otis y los casos sintéticos siguen en la red. Se conserva el límite de las mediciones ya publicadas del presupuesto. Sigue pendiente la medición para `missing` y la prioridad de `partial` y `unknown`. La reconstrucción de reapertura conserva el vínculo por secuencia y traza las referencias ausentes.
- **Siguiente replay.** La pasada de arriba se ejecutó el 24-nov-2026. El registro está debajo. No queda otro replay autorizado: el primero que todavía pierde el significado es T3 del caso 117.

#### Aceptación T1–T5 del 24-nov-2026

**Puerta offline, antes de gastar un replay.** El árbol de trabajo coincidió con `4c2ee25f94bea4d79aa74ddb86b0909df4e4bdea`, índice real limpio. Sobre ese árbol, sin el parche posterior: las cadenas 110, 112, 113 y la paráfrasis del 113 dan 5/5 con publicación y recarga por turno, y el contraejemplo de un solo resultado queda `partial`. Regresiones acumuladas `FIELD_CHECK_OUTCOME=true` 536/5012/0/0/0 y `false` 536/5010/0/0/0. Seguimiento (continuidad, reapertura, foto, publicación, percepción, respaldo y foco) `true` 760/9796/0/0/1 y `false` 760/9794/0/0/1. Suites `true` 6147/50697/0/0/187 y `false` 6147/50695/0/0/187. Igual a la referencia. Logs en `tmp/field_companion/acceptance_20261124/`. La suite no se repitió después de los parches.

**Parches y batería posterior.** Tres cambios, cada uno con una prueba que fallaba antes: el esquema estricto omite `type` cuando el `enum` incluye `null`; una cláusula de resultado del mecanismo se cubre con el componente que la observación ya ata a la falla; «la maniobra se completó» entra en la misma exención que «se completa», y un mandato como «ajuste el contacto» sigue fuera. Batería acumulada después de esos cambios: `true` 537/5034/0/0/0 y `false` 537/5032/0/0/0. La prueba de más es la cobertura de las dos preguntas vivas de T3. Árbol de esa batería y del último replay, antes de este registro: `32a59da0d8f663ed7bab811f5ed62d61b47ce420`. Difiere de `4c2ee25` solo en `interpreter_anthropic_client.rb`, `turn_perception.rb`, `document_identity_scope.rb`, `haiku55_direct_cut_test.rb` y `thyssen_b_replay_test.rb`.

**Replay.** Las cuatro corridas usan el runner, `STAGE1_FULL=thyssen`, Haiku, un caso nuevo, la foto del guion en T4, la BD `smart_deal_stage1_live` y la KB `Y7RZWMFJSR` solo lectura. `FIELD_CHECK_OUTCOME=true` solo en el proceso. El cuerpo Anthropic del intérprete declara `claude-haiku-5-5`. El ledger registra `claude-haiku-5-5-direct`. Ninguna llegó a 5/5.

| Corrida | Árbol | Caso | EXIT | Resultado | USD |
| --- | --- | --- | --- | --- | --- |
| `20261124T122918Z` | `4c2ee25` | 114 | 2 | 3/5 | 0.044596 |
| `20261124T123918Z` | `45b2ce82` | 115 | 2 | 4/5 | 0.046540 |
| `20261124T124733Z` | `e768a2b5` | 116 | 2 | 2/5 | 0.048843 |
| `20261124T125826Z` | `32a59da0` | 117 | 2 | 3/5 | 0.047636 |

**Caso 114, primer desvío compartido.** En los cinco turnos la secuencia `interpreter_failure` es un 400 de Anthropic: `Enum value 'unknown' does not match declared type '['string', 'null']'`. El cuerpo manda `pending_resolution` con `type: ["string","null"]` y `enum: ["unknown","absent","value","seek", null]`. No hay `interpreter_raw` ni `part_replies`. T1, T2 y T4 pasan la rúbrica porque no tienen que asentar una parte. T3 y T5 fallan la persistencia por esa misma causa. T3 además rechaza el seguimiento de medición con `operation_on_unconfirmed_reference`; el borrador todavía veía abierta la pregunta de T2. Trazas en `tmp/field_companion/stage1_live/20261124T122918Z/`.

| Turno | Correlación | Rúbrica |
| --- | --- | --- |
| T1 | `query:76b7c1f0-7854-4562-a149-b2b56ecf0727` | PASS. Pregunta publicada igual al pendiente. |
| T2 | `query:96da218a-93d2-462f-90f5-c1fb0ece0d6b` | PASS. Conserva el desalineamiento y pregunta enganche y EA. |
| T3 | `query:874e3a10-2d93-4ddc-8a8b-cdd07b34eb73` | FAIL. Sin respuesta persistida. |
| T4 | `photo:ab3af0bd-eebc-4bfc-adab-2c26fd1704a3` | PASS. Abre `q3/p3` y guarda 0 Vcc con esa correlación. |
| T5 | `query:0c00a1ff-7bde-450e-9fb8-130b51c9d88f` | FAIL. El pendiente de T4 sigue. Consecuencia del 400. |

**Caso 115.** El intérprete ya responde. T1 `query:e829f163-8b66-4a62-9c64-5eba45583985`, T2 `query:fa9cfd80-ecc4-4df2-9c66-940a3a829a32` y T5 `query:a780f27d-9080-4d62-a63e-3cda057a762f` pasan. T4 `photo:fe8e1909-8c91-4fd9-8cf6-6cbe840e8347` abre `q4/p4` y T5 la asienta `complete` con `settled_this_turn=true`. T3 `query:bbee71fc-d121-4eda-8fae-ecb325474d62` es el primer desvío propio: `interpreter_raw` 6 marca `q2/p2=partial` y escribe que falta el procedimiento de la empresa. La cita ya dice que la puerta cierra y engancha y que EA sigue. `check_outcome` 13 guarda ese `partial`.

**Caso 116.** T1 `query:bf9451cd-129c-4b38-9ad1-0be65ecbabd2` y T2 `query:2d8b0dc0-4c94-4c31-9c58-a3a55a499636` pasan. T3 `query:76b92afe-69c1-4923-9bb2-9adad24e4a8f` vuelve a dejar `p2=partial` y no publica pregunta: el seguimiento de voltaje en P28 sale rechazado por `operation_on_unconfirmed_reference`. T4 `photo:f028a4a2-7bf5-446c-a292-d85c3b933816` tiene causa propia: `companion_claim_backing` 45 quita «Según [4], el punto debe tener +110 Vcc…» por `unbacked_citation`. La oración no nombra RA-53/P28 y no tiene la forma que `bind_table_quantity` reescribe. T5 `query:32120826-1757-4681-9ce3-45eae41fc2fb` también tiene causa propia: el borrador dice que la maniobra se completó y EA desapareció, y `companion_reference_filter` 40 elimina esa oración porque `ajuste` cae en `OPERATION_PATTERN`.

**Caso 117, resultado vigente. 3/5.** Trazas en `tmp/field_companion/stage1_live/20261124T125826Z/`. Gasto `0.047636` USD (generación `0.015930`, rerank `0.010000`, visión `0.021706`). 106385 tokens de entrada y 10579 de salida.

| Turno | Correlación | Publicación y recarga |
| --- | --- | --- |
| T1 PASS | `query:55e99094-528c-421c-9ae7-34e877752dcf` | Parte de EA y de la puerta abierta. Cita la línea de trincos con la condición de puerta abierta. La pregunta publicada es el pendiente `q1`. |
| T2 PASS | `query:fa167cd1-5391-40f6-9937-10f8dabded74` | Reconoce el desalineamiento. Pregunta cómo quedó el enganche y qué pasó con EA y la puerta abierta, con la corrección todavía como condición. `q1/p1=complete`. El pendiente recargado es el que recibe T3. |
| T3 FAIL | `query:4661af99-e1cc-4d3f-8be7-bee363e1fb85` | Primer desvío. Ver abajo. |
| T4 PASS | `photo:137ee6f9-030f-42de-b122-5d286307a87d` | Abre `q4/p4`. La observación «medí 0 Vcc en RA-53/P28 respecto de RA-94/A-» queda con esa correlación. El texto separa la lectura del técnico y publica +110 Vcc con la función de la fila. |
| T5 FAIL | `query:8432f5de-39a8-4243-8011-69b3fa9f6d41` | Causa propia, separada de T3. La publicación conserva el ajuste, +110 Vcc, la maniobra completada y EA desaparecido, atribuidos al técnico. Al recargar, `q4/p4` no está `complete`, `settled_this_turn=false` y el pendiente está vacío. |

**Primer desvío de 117, T3 secuencia 6.** El mensaje admitido es «Alineé el trinco y ahora la puerta cierra y engancha, pero el display sigue marcando EA». La pregunta que T2 dejó es «Una vez corregido el trinco según el procedimiento autorizado de la empresa, ¿cómo quedó el enganche y qué pasó con el EA y la puerta abierta?». `interpreter_raw` devuelve la cita de ambos resultados y `state=partial`, con `missing`: «qué pasó con la puerta abierta (el EA se indica como persistente, pero el estado de la puerta abierta ya queda cubierto por cierre y enganche)». `perception_applied` 7 la acepta. `check_outcome` 13 guarda `q2/p2=partial` y `settled_this_turn=false`. La cobertura no la promueve: la cláusula del mecanismo es «cómo quedó el enganche», no «el trinco», y «la puerta abierta» no es el sustantivo suelto que la observación de puerta abierta ya sabe contestar con «la puerta cierra». El texto publicado distingue el cierre mecánico de la señal, pero repregunta el cierre y no pregunta por el contacto ni por P28. Reproducción offline: la misma pregunta y la misma cita, con el estado de T2 del fixture, siguen en `partial` dentro de `test_case_114_T3_settles_the_latch_and_the_fault…` para la forma ya cubierta; esta redacción de «el enganche» y «la puerta abierta» es la que queda sin promover.

**T5 de 117 no es consecuencia de ese parcial.** `interpreter_raw` 6 ata `q4/p4` con la cita «no cerraba eléctricamente, lo ajusté» y la deja `partial` porque la pregunta de T4 también pedía si el contacto cambiaba al enganchar y soltar. El filtro ya no quita la oración del resultado. El fallo de la rúbrica es solo `photo_contact_part_settled`: el pendiente desaparece sin un `complete` persistido en la parte que abrió la foto.

Sigue pendiente la medición del presupuesto de contexto para `missing`, `partial` y `unknown`.

#### Diagnóstico contextual de F2 · 24 de noviembre de 2026

Con `FIELD_CHECK_OUTCOME` activo, el intérprete de `FieldCases::TurnContext` entrega una propuesta de diagnóstico en el mismo uso de herramienta que ya extrae los hechos y vincula las respuestas. `diagnosis.status` establece si el síntoma original persiste, quedó ausente en una prueba reportada o sigue indeterminado. El estado de la comprobación sigue en `part_replies`. El cierre exige una cita literal del resultado funcional, otra del síntoma y ninguna comprobación indispensable sin resolver. El caso y sus turnos siguen disponibles para revisión.

El modelo propone un único objetivo y, cuando necesita documentación, términos breves para la consulta RAG. Las rutas de alcance conocido y de referencia incorporan esos términos en la recuperación existente dentro de su presupuesto de texto. Rails mantiene el filtro de corpus, la autorización de documentos, el número de llamadas de interpretación y generación, y los controles de aplicabilidad. El generador recibe la propuesta, los hallazgos y las fuentes en la llamada que ya tenía. En T3 puede usar la descripción documental de la señal para pedir un hallazgo del componente. Una tabla que identifica un borne o declara un valor sigue siendo insuficiente para autorizar una medición. En T4 el valor documental se vincula al punto y a la condición de la misma fila, por separado de la lectura de terreno y de lo visible en la imagen.

Se evaluaron tres opciones:

| Patrón | Costo y latencia | Mantenimiento y trazabilidad |
| --- | --- | --- |
| Intérprete especializado y generación con RAG acotado, elegido | Una interpretación y una generación por turno, con la recuperación y la visión existentes. El techo del intérprete en casos sube de 1024 a 1536 tokens y se mantienen los límites de tamaño en Rails. El uso real se medirá con Haiku en una corrida autorizada. | Reutiliza `TurnInterpreter`, `AnswerContract`, `CheckOutcome`, `FollowupQuestion` y `CloseTurn`. Los eventos `diagnostic_turn` y `check_outcome` permiten distinguir la propuesta, los vínculos aceptados y el cierre. |
| Segunda llamada de evaluación | Agrega una llamada serial y requiere definir cuándo se dispara y qué hace si falla. | Da un juicio independiente sobre ambigüedad, con otro prompt y contrato que mantener. Se puede medir su beneficio con los casos de discrepancia de Haiku. |
| Agente con bucle de herramientas y checkpoints | El número de consultas y el tiempo de ejecución dependen del bucle. Requiere presupuestos y deduplicación adicionales. | Introduce otro mecanismo de continuidad y recuperación donde el caso ya tiene admisión, revisión y escritura transaccional. |

Referencias consultadas: [patrones de Anthropic](https://www.anthropic.com/research/building-effective-agents), [salidas estructuradas de Claude](https://platform.claude.com/docs/en/build-with-claude/structured-outputs) y [persistencia de LangGraph](https://docs.langchain.com/oss/python/langgraph/persistence).

Cuando el modelo entrega una propuesta válida, Ruby deja de promover o rebajar la comprensión del `part_reply` por expresiones de estado, alternativas, mecanismo o resultado compuesto. Valida la forma, los identificadores, el fragmento literal, los conflictos y el presupuesto. El generador deja de recibir las heurísticas léxicas de próxima comprobación de la ruta de referencia para esos turnos. Se conserva la ruta histórica para el modo apagado y las capturas sin propuesta. La rúbrica del runner toma el id de T2 del pendiente adjunto al estado inicial de T3, y registra el objetivo, los hechos citados y la decisión de seguimiento para revisión humana. Los otros predicados léxicos siguen como alertas de los guiones históricos.

Las preguntas nuevas conservan su propósito y la correlación que las publicó. Un pendiente diagnóstico puede volverse `obsolete` con evidencia del turno y una razón persistida. El registro enlaza las respuestas anteriores que sustituye y se distingue de `complete`. Un chequeo de seguridad o sin clasificar sigue pendiente si falta el resultado. La pregunta que retoma el dato faltante conserva sus ids. Si la pregunta nueva no se puede almacenar, pasa la misma comprobación de presupuesto antes de publicarse. Tras filtrar una respuesta de cierre, se recupera el fragmento literal del resultado reportado que haya desaparecido, atribuido al técnico y sujeto a la guarda de publicación. El alcance es la prueba declarada.

| Casos y captura | Primera capa responsable o primer resultado | Cobertura offline |
| --- | --- | --- |
| 110 · `20261123T183609Z` | T3 `interpreter_raw` 6 omitió el vínculo y `check_outcome` 13 no asentó respuesta. En T4, `companion_claim_backing` 43 y publicación 46–47 perdieron el valor. | Cadena capturada, faltante real y valor asociado a fila. |
| 111 · `20261123T201111Z` | La captura original dio 5/5. Al repetirla offline, la rúbrica posterior rechazaba la condición de T2 «Si ya corregiste…». La publicación y la recarga coincidían. | La rúbrica admite una cláusula condicional antes del signo de apertura y sigue rechazando una reparación afirmada como cumplida. |
| 112 · `20261123T201533Z` | T2 rechazado primero por la rúbrica. En T5 el recorte de observaciones desplazó un hallazgo anterior. | Cadena capturada con paráfrasis y conservación de hallazgos. |
| 113 · `20261123T210215Z` | T2 `perception_applied` 7 rechazó la resolución mal formada y el resultado se recuperó. La rúbrica volvió a rechazar una condición válida. T5 `companion_reference_filter` 40 retiró la maniobra. | Cadena capturada, variante y guardas de valores y operaciones. |
| 114 · `20261124T122918Z` | T3 `interpreter_failure` 5, HTTP 400 en el enum nullable. La misma causa se repitió en los cinco turnos. | Contrato estricto sin `type` en ese enum y descarte de respuestas truncadas. |
| 115 y 116 · `20261124T123918Z` y `20261124T124733Z` | T3 `interpreter_raw` 6 confundió una condición de procedimiento con un resultado pendiente. En 116 T4 respaldo 45 retiró el valor sin punto, y en T5 filtro 40 retiró el resultado funcional. | T2/T3 de la cadena original con la condición de procedimiento, T4 con valor ligado a una fila citable, y restitución de resultados en T5. La guarda sigue rechazando la afirmación documental ambigua de la captura. |
| 117 · `20261124T125826Z` | T3 intérprete 6 devolvió `partial` aunque su explicación reconocía la implicación. T5 intérprete 6 dejó pendiente una cláusula adicional, y la escritura posterior a publicación dejó el pendiente vacío. | T3 con la pregunta histórica y la cita completa en el contrato contextual. T4 pregunta por el estado del contacto, y T5 cierra esa parte exacta. La cláusula adicional capturada se prueba aparte y queda parcial hasta que se aclare o se retire expresamente con evidencia. |

La prueba integrada usa `Stage1Live::THYSSEN_B`, el archivo original de T4 verificado por SHA-256, fragmentos de las páginas 24 y 9 y recarga real de Rails entre los cinco turnos. Las respuestas de interpretación, visión, recuperación y generación son dobles offline. Confirma el encadenamiento y los límites de publicación. La capacidad de Haiku de producir por sí mismo las nuevas decisiones queda como criterio de la validación posterior. Las variantes cubren persistencia de la falla, dato indispensable ausente, descarte trazable, conservación de seguridad y evidencia inválida. Se ejecuta la batería anterior en ambos estados de la bandera.

Para la revisión posterior, el runner existente acepta `STAGE1_FULL=thyssen`, `STAGE1_FULL=otis` y `STAGE1_FULL=case23`. El recorrido Thyssen debe mostrar el objetivo contextual en el resumen y conservar los ids entre la pregunta publicada y las respuestas de T3 y T5. Revisar por turno `diagnostic`, `diagnostic_followup`, `outcome`, `published.txt` y `reloaded_state.json`. Si una prueba falla, localizar el primer evento divergente antes de ajustar el siguiente turno. Esta revisión queda pendiente de una autorización nueva.

#### Caso 118 · Reparación offline

La corrida `20261124T170022Z` dio 2/5. En T2 y T5, `interpreter_raw` 6 atribuyó al turno un síntoma del historial y la percepción 7 rechazó el diagnóstico. T2 también omitió el vínculo con el pendiente. T5 entró a la interpretación histórica y perdió una respuesta negativa válida por significado. El intérprete contextual pide evidencia del mensaje corriente y permite una única reparación si el diagnóstico es inválido o se declara respondida una parte y se omite su vínculo. Conserva los límites y registra la llamada adicional.

T4 sí entregó una lectura, pero esa lectura no determina por sí sola el estado físico del contacto. El seguimiento 44 se rechazó por falta de vínculo. Si la foto añade evidencia y queda una sola pregunta de terreno vigente, la publicación puede volver a mostrar esa pregunta validada con los mismos identificadores. T4 aporta la correlación de publicación. T5 asienta la respuesta a esa misma parte. La rúbrica exige publicación y recarga en el turno de foto, tanto para una parte nueva como para una reformulación vinculada.

Se añadieron pruebas offline de recuperación en T2 y T5 con salidas simuladas y de continuidad real de texto, foto y recarga para ambos recorridos de T4. La generación nueva queda para una sola corrida con el runner.

#### Caso 119 · Autoridad única de las comprobaciones

La corrida `20261124T174302Z` dio 2/5. En T2 la percepción 14 conservó un parcial válido de una pregunta compuesta sobre la condición inicial. El seguimiento 46 descartó el resultado posterior a la intervención porque el generador propuso una pregunta distinta sin una transición en el estado. T3 heredó aquella pregunta y T4 reescribió su alcance usando los mismos identificadores. En T5 las salidas 6 y 13 volvieron a usar síntomas del historial y omitieron la respuesta al contacto. Además, la ventana de observaciones perdió el hallazgo inicial aunque el ledger todavía lo referenciaba.

El segundo intento genérico se sustituye por una revisión enfocada cuando la comprobación activa única queda sin resolver o el diagnóstico es inválido. Esa llamada usa un contrato pequeño de decisión y selecciona índices de fragmentos literales del mensaje actual. Rails aporta los identificadores de la comprobación y aplica las guardas del ledger. Un parcial puede conservar su cita y, si el dato anterior perdió pertinencia, quedar enlazado a un registro `obsolete` con causa. Una comprobación obligatoria o sin clasificar conserva su protección. El límite de la revisión es 640 tokens de salida y se admite una sola llamada adicional bajo el presupuesto existente.

La generación contextual recibe un único contrato de seguimiento. La ruta histórica conserva su contrato. El escritor distingue continuar la pregunta vigente de abrir otra. Para continuar conserva texto e identificadores y registra el turno en que la publicó. Un cambio de pregunta requiere una transición previa en el ledger. La compactación de observaciones del caso prioriza los fragmentos cubiertos por el mismo mensaje y protege los hallazgos ligados a una comprobación.

La prueba de caso 119 reutiliza la pregunta original de T1, la salida inicial de T2, la pregunta que antes se descartaba, la salida inicial de T5 y el estado recargado real de la foto para probar la retención. La prueba de integración usa la foto original, el publicador, la recarga y la rúbrica del runner. Las decisiones de la nueva revisión se simulan para verificar el contrato offline. La comprobación de esas decisiones con generación nueva sigue pendiente.

#### Caso 120 · Cierre de F2 en vivo

El 24 de noviembre de 2026, Thyssen B T1–T5 terminó **5/5, EXIT 0** sobre el commit `b6cad608e8bc7f7f1a9c3ca670dd2ac83e62b139`, árbol `3ac900418f6c797ef26300fdf70239ab44d31f66`. El candidato tenía el diff vacío. El generador de texto fue Haiku (`claude-haiku-5-5-direct`). El costo total del runner fue USD 0,049307. Evidencia en `tmp/field_companion/stage1_live/20261124T181108Z/` (`candidate.json`, `exit_code.txt`, `spend.json` y cinco capturas). T4 deja `q3/p3` y conserva la lectura del técnico y los respaldos de las páginas 9 y 10. T5 cierra esa parte, conserva los hallazgos previos y limita el resultado a la maniobra reportada.

#### F3 · Fotografía y procedencia

La rama parte del commit y árbol validados del caso 120. El repositorio local no contiene el objeto `afefce84`, por lo que este registro incorpora el cierre documental. El worktree principal sigue en `941b0832eb138d48b2b3e6a097cc51a46de007eb`.

**Interpretación y estado.** Visión entrega la observación aceptada antes de la interpretación del mensaje fotográfico. El intérprete recibe el mensaje literal, la foto correlacionada, las comprobaciones abiertas y el historial del caso. En la misma salida puede marcar una parte existente como completa o parcial con `source: photo` y una cita presente en la lectura de esa imagen. El contrato guarda sus ids, la correlación y los offsets. Una cita del técnico sigue anclada a su mensaje. `DiagnosticReview` retiene su condición de llamada y distingue los índices visuales de los índices del técnico. El estado del síntoma y el resultado de la maniobra exigen evidencia del mensaje del técnico. Al reabrir, el contrato recupera la foto por la correlación de un turno completado del mismo caso, aunque ese turno haya salido de la ventana de historial.

**Proyección y publicación.** La lectura aceptada conserva los rótulos y un resumen de hasta 300 caracteres. La evidencia original de la foto sigue disponible en su propio adjunto. Cuando el turno publica una respuesta a la foto, conserva la lectura de visión en `render.visual_summary`. El resumen compacto viaja en un bloque con procedencia y correlación. En el camino F3, se retiraron la segunda copia del bloque y la línea sintética `[FOTO]` del historial. La interfaz conserva la respuesta publicada y su procedencia. Una observación visual que ya pasó las guardas puede publicarse en la ruta de referencia sin una cita documental. El manual conserva su propia validación de fuente y aplicabilidad. `PhotoTurn#publish` mantiene el mismo pendiente que instala `TurnContext#install_published_pending!`. La nota de derivación usa el número de turnos completados del caso, incluidas las fotos y los turnos fuera de la ventana de contexto.

**Retrieve.** La consulta fotográfica compuesta del snapshot ya empieza por el mensaje admitido. En el camino F3 se usa esa consulta con el filtro y la ventana existentes y se ordenan sus candidatos contra el mensaje actual. El segundo `Retrieve` que `with_turn_candidates` hacía con el mensaje crudo se omite para este turno. La traza T4 del caso 120 confirma que la primera recuperación ya devolvía las dos filas citadas (`chunk_p9_3.txt` y `chunk_p10_1.txt`). De los cinco candidatos añadidos por la segunda búsqueda, ninguno fue citado. Las primeras recuperaciones de Otis 29 T1 y T3 también contenían la fila citada de p. 42.

| Llamadas medidas con dobles | F2 | F3 con bandera encendida | Bandera apagada |
| --- | ---: | ---: | ---: |
| Retrieve en el turno de foto con pin y referencia | 2 | 1 | 2 |
| Intérprete, turno fotográfico con percepción válida | 1 | 1 | 1 |
| Generador, turno fotográfico | 1 | 1 | 1 |
| Visión, turno fotográfico | 1 | 1 | 1 |

Los recorridos Thyssen B con revisión conservan la llamada de revisión cuando ya la necesitaban. El conjunto de comprobaciones prueba el fragmento manual entregado al generador y el resultado publicado. El comportamiento de búsqueda se verificó con dobles y trazas existentes.

**Casos offline.** Thyssen B T1–T5 conserva la lectura del técnico en T4 y cierra la parte publicada en T5. Otis 29 T1 conserva COR/CR y T3 guarda los residuos como observación de la foto, junto al DCL reportado como no verificado. Thyssen 28 A T1 es el control fotográfico independiente de F3. Usa el mensaje original y la misma imagen de esquema que el caso B usa en T4, con lectura de visión capturada. Verifica que EA procede del técnico y los rótulos PV-1 y PV-2 de la imagen. B T1 sigue siendo texto. Una variante nueva responde una comprobación solo con un rótulo visible y verifica el mismo id de parte y la cita tras reabrir.

**Regresión.** La prueba de integración falla sobre F2 al encontrar dos bloques visuales y pasa con uno. La prueba de la foto que responde una comprobación comprueba además que una cita tomada solo del mensaje se rechaza como evidencia visual. La guarda de referencia conserva el rótulo observado y sigue rechazando atribuirle una función o indicar una intervención que ese rótulo no respalda. Las cadenas de acumulación incluyen Otis 29 completo, Fermator 23 T1–T3, Thyssen B y las reproducciones históricas de F1 y F2. La línea base completa sobre `b6cad608` registró 6162 pruebas en ambos modos, con 50510 aserciones en `true` y 50508 en `false`, sin fallos ni errores y con 203 omisiones por modo.

**Resultados offline de F3.** Ambas suites completas se ejecutaron en copias y bases PostgreSQL locales separadas. RuboCop revisó los 24 archivos Ruby modificados y terminó sin infracciones.

| Ejecución | FIELD_CHECK_OUTCOME | Pruebas | Aserciones | Fallos | Errores | Omisiones |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Batería acumulada | `true` | 628 | 8327 | 0 | 0 | 1 |
| Batería acumulada | `false` | 628 | 8325 | 0 | 0 | 1 |
| Minitest completo | `true` | 6166 | 50574 | 0 | 0 | 203 |
| Minitest completo | `false` | 6166 | 50572 | 0 | 0 | 203 |

La auditoría optativa del worker fotográfico se ejecutó aparte con el JPEG preparado de la traza del caso 120, `576 × 448` y SHA-256 `db42165ba1559b2a4d4ed9dd04abcd94f0c8d2c2103bbb3c4d194b3bd5fc91e9`. En cada modo pasó una prueba con 89 aserciones y los proveedores simulados.

**Validación en vivo del 24 de noviembre de 2026. Bloqueada por el producto.** Una corrida por guion, sin reintento. Commit `a48121b2f205f8f3b7ca48344bd64cfd8da0583a`, árbol `06497770939f19ebc4e13c8c6428ae0c133c3bc1`, diff vacío (`candidate.diff_sha256` `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`). Generador Haiku (`claude-haiku-5-5`). Visión `claude-sonnet-5-5`, el modelo que fija `Rag::GuardedPhotoVision`. BD local `smart_deal_stage1_live` (95 casos antes, 97 después; `smart_deal_development` no tiene `field_cases`). KB `Y7RZWMFJSR` en solo lectura, bucket `multimodal-source-destination`. Los directorios quedaron en este worktree, no en el principal.

Otis 29, `tmp/field_companion/stage1_live/20261124T192919Z/`, caso 121, EXIT 2, 0,053182 USD (generación 0,019846, rerank 6 × 0,002, visión 0,021336). Latencia de turnos 117 532 ms. T1 y T3 hacen un solo `Retrieve` y un solo bloque `Photo Evidence`. El `observed_summary` de T1 tiene 299 caracteres; el de T3 tiene 300 y queda cortado en «No se alcanza a dist». T1 conserva COR y CR en la lectura y en el prompt (`bodies/b0023.txt`), con procedencia `photo:b8db97b6-de7c-4b72-ad6d-c2a9e885efa2`; la rúbrica pasa. La publicación no nombra esos rótulos. T3 `photo:93306987-e2e4-4097-bd89-4d4eaf9ff52c` atribuye los residuos a la imagen y los separa del relato, pero repite la pregunta DOS. Falla real `advances_from_photo_and_report`. Primera divergencia: secuencia 45, el mensaje del generador (`bodies/b0029.txt`) ya ordena repetir q1.p1 y nombrar la foto antes de la siguiente comprobación. Lo escriben `Rag::DiagnosticTurn#prompt` y `Rag::ActivePhotoContext#generation_block`. El generador, secuencia 47, obedece y deja la pregunta DOS dentro de `<seguimiento>`. T4 y T5 heredan esa pregunta. En T5 la percepción (secuencia 7) descarta el diagnóstico con `invalid_proposal` y deja el movimiento en `report` por `pending_answer_incomplete`. La revisión (secuencia 14) queda `applied: false`. No hay evento `companion_followup`. La publicación no trae pregunta y, al recargar, q1 sigue con el `asked_cid` de T4. `residue_named_as_likely_explanation` y `dfc_suggestion_backed_when_made` son falsos rechazos de rúbrica; `previous_check_addressed` no lo es. T2 y T6 pasan. En T6 el bloque de comprobación numera «turno 3» y «turno 4»: `CheckOutcome#turn_of` indexa `conversation_history` y esa lista no cuenta las fotos. q1.p1 queda `unknown` con la cita «No verifique DCL». `referral_note` no se emitió porque había diagnóstico (`CompanionDirectAnswer#current_text`).

Thyssen B, `tmp/field_companion/stage1_live/20261124T193209Z/`, EXIT 2, 0,044794 USD (generación 0,017299, rerank 5 × 0,002, visión 0,017495). Latencia de turnos 91 086 ms. T1, T3 y T4 pasan. T4 hace un `Retrieve`, visión y generador, más la revisión porque q3 seguía abierta. El resumen guardado tiene 300 caracteres e incluye PV-1, PV-2 y PV-3. La publicación no atribuye el 0 Vcc a la foto ni al manual. T2 falla solo `asks_result_after_correction`: la pregunta pide el resultado cuando el trinco quede enganchado y no da un procedimiento. Es un falso rechazo; el veredicto automático se conserva. T5 `query:b7ebb7a6-8bf5-4605-8de8-163e4ae04078` no cierra. Primera divergencia: secuencia 7, `TurnPerception#adjust_move`, razón `pending_answer_incomplete`, porque el intérprete no trajo `part_replies` y `pending_answer?` no acepta `pending_resolution: value` con el contrato activo. La revisión, secuencia 13, dijo `complete` sin `answer_ref`; `DiagnosticReview#apply` devolvió nil (secuencia 14, `applied: false`). El borrador de la secuencia 45 cierra sin pregunta. La secuencia 46 republica q3: `BedrockRagService#finish_companion_turn_generation` llama a `FollowupQuestion.republish_pending` cuando no hay `<seguimiento>` y `DiagnosticTurn#closes?` es falso.

Thyssen 28 A T1 no tiene modalidad en el runner. Sigue siendo el control offline `independent Thyssen A photo keeps schematic labels apart from the reported EA`. No se reejecutó: la base de test es la compartida con el worktree principal. Fermator 23 no entra en la aceptación en vivo de F3.

Receta offline, sin tocar producción en esta validación. Para Otis T3, reenviar el mensaje, la lectura de visión y el pendiente DOS de `otis-t3/capture.json` por `CompanionDirectAnswer.prepare` y afirmar que la pregunta publicada trata de la hoja o la guía y no repite DOS, mientras el resumen de residuos sigue en la observación visual. Para Thyssen T5, reenviar el `tool_input` de la secuencia 6 y la salida de revisión de la secuencia 13 con el pendiente q3 de T4: hoy la percepción deja `report`, la revisión no se aplica y un borrador sin `<seguimiento>` recibe otra vez la pregunta del contacto. El arreglo tiene que decidir en un solo lugar si una prueba que despeja el síntoma cierra la parte o si la pregunta abierta se republica. Hoy esas dos decisiones viven en `TurnPerception#pending_answer?`, `DiagnosticReview#apply` y `finish_companion_turn_generation`.

El runner usado fue:

```sh
env -u BUNDLE_PATH -u GEM_SPEC_CACHE -u STAGE1_TURNS \
  KNOWLEDGE_BASE_S3_BUCKET=multimodal-source-destination \
  SHARED_SESSION_ENABLED=false FIELD_CHECK_OUTCOME=true STAGE1_LIVE_CONFIRM=1 \
  STAGE1_FULL=thyssen STAGE1_DATABASE=smart_deal_stage1_live \
  RAILS_ENV=development bin/rails runner script/field_companion/run_stage1_live.rb
```

El mismo runner acepta `STAGE1_FULL=otis` para Otis 29 y `STAGE1_FULL=case23` para Fermator 23.

### 8. Prompt para ejecutar la etapa autorizada

> Implementa la etapa autorizada del rediseño de Danebo Field Companion. Lee primero `docs/field_companion/DISENO_FIELD_COMPANION_20261119.md` en el HEAD de trabajo, el registro de cierre de las etapas previas y las instrucciones del repositorio. Identifica el SHA real de partida y contrasta el diseño con el código actual. Si el código ya resuelve un punto, reutiliza la solución y actualiza la etapa con evidencia.
>
> Establece la línea base offline de la red de regresión y ejecuta los criterios de aceptación de la etapa. Evalúa la respuesta por significado, procedencia y alcance. Verifica el estado persistido tras recargar donde corresponda. Si aparece una regresión, sigue la traza hasta la primera etapa del turno donde diverge, corrige esa causa y repite las pruebas. Distingue los fallos heredados de los introducidos y separa los resultados con dobles de cualquier validación real del modelo. Mantén las llamadas a servicios en vivo y los despliegues sujetos a autorización explícita.
>
> Antes de dar la etapa por cerrada, actualiza el plan con el estado, las pruebas, los resultados y los hallazgos verificables. Si un hallazgo cambia el trabajo pendiente, corrige en el mismo documento el alcance, las dependencias o la aceptación de las etapas afectadas. Deja el plan listo para continuar desde ese punto.
