# Plan: capacidad de generar conocimiento desde documentos técnicos visuales complejos

> **Estado:** Fases 0-3, 2b y 3b cerradas. El Gate A falló (4 aristas falsas de 23) y **el
> Gate A-bis SE SUPERÓ** (2026-08-01, I-26): **19 aristas en 18 páginas, 19/19 correctas, 0
> incorrectas**, revisadas todas con visión. La **decisión humana #4** está **respondida**
> (2026-08-01, **opción B**: se espera a T2 — la Fase 4 se mergea con el flag apagado y la
> **Fase 7 no se ejecuta con T1 solo**). **La siguiente fase es la 4.**
> Lo ejecutan varios modelos, una fase cada uno.
> **Antes de tocar código, lee "Cómo usar este documento".**

---

## 📍 Dónde estamos y qué sigue (actualizado 2026-08-02, tras el Gate B)

⚠️ **revisado en I-49 (2026-08-02). Esta sección está superada: los tres pasos de abajo están
cerrados y la Fase 7 ya está en marcha.** El estado vigente es: script escrito (PASO 1) y revisado
(PASO 2, I-49 — cuatro defectos corregidos, 18 runs / 0 failures). **Lo siguiente es el PASO 3: lo
corres tú en la terminal**, 6 páginas, ~$0,40, con el comando del
[RUNBOOK del Apéndice G](#apéndice-g). Dos cosas que I-49 cambia y hay que saber antes de correr:
el comando **necesita `ACCOUNT_ID`** (se le había olvidado al runbook), y **la visión no aporta
ningún registro al chunk** — `documented_components` no lo consume la ruta de ingesta, así que las
98 páginas del PASO 5 costarían ~$5,18 para indexar sólo T1. Decídelo en el go/no-go, no antes.
**Y sigue pendiente el punto 4 del Protocolo:** el script y su test están sin commitear.

**Estado en una frase:** todo lo que había que construir está construido y cerrado (Fases 0-6, Gate
A-bis, Fase 5, Gate B). El Gate B midió T2 y **apagó sus relaciones**; T2 aporta identidad de
componente y nada más ⚠️ (**y ni eso llega al chunk — I-49**). Nada está roto ni a medias. Lo que
queda son **tres pasos**, y el primero es una pregunta al dueño, no código.

| | Paso | Con qué modelo | Coste API | Bloquea a |
|---|---|---|---|---|
| ~~1~~ | ~~**Decisión humana #6:** ¿se ejecuta la Fase 7 con las aristas de T1 solas?~~ | ✅ **RESPONDIDA 2026-08-02: sí, opción (a)** | $0 | — |
| ~~2~~ | ~~**Fase 5b:** medir si las teselas a 300 dpi arreglan el error que hundió el Gate B~~ | ✅ **HECHO (I-47)** — corrida $3,7559, juicio de 278 relaciones | — | — |
| ~~3~~ | ~~**Medir `vision_topology_v3`**, el prompt escrito y nunca ejecutado (I-42)~~ | ✅ **HECHO de rebote (I-48)** — la corrida de 5b usó v3 | — | — |

⚠️ **revisado en I-47 e I-48 (2026-08-02): los pasos 2 y 3 están cerrados. Sólo queda el 1.**
El paso 2 se midió y **la hipótesis quedó refutada** (88,49 %, LI 84,14 % < 85 %; el tipo C no se
mueve y los tipos A y B empeoran): el flag `INGESTION_VISION_TIER_ZOOM_TILES` no se enciende y la
degradación de T2 a campos no-relacionales es **permanente**. El paso 3 se cumplió sin coste
adicional porque la corrida del paso 2 usó `vision_topology_v3` — lo que a la vez **confunde** el
experimento (I-48). **Coste real de los dos pasos juntos: $3,7559.** Detalle en el §2-bis del
[informe](gate_b_calibracion_vision.md).

**La consecuencia para el paso 1:** la decisión humana #6 **pierde su opción (c)** ("esperar a que
la Fase 5b diga algo"). Ya dijo. Quedan (a) ejecutar la Fase 7 midiendo identidad de componente +
las 19 aristas de T1, o (b) no ejecutarla.

**Por qué decía "córrelo tú" y no un agente:** los pasos 2 y 3 eran un comando de una línea. Un
agente que lo lance, espere y lea el log consume más tokens de su propio saldo que la medición
entera. Trae al modelo caro **sólo para juzgar**, que es lo que ningún comando puede hacer. Detalle
en el [Apéndice H](#apéndice-h--presupuesto-saldo-y-cómo-no-quedarse-a-medias). Confirmado en la
práctica: la corrida costó $3,76 de API y el juicio de las 278 relaciones fue todo el trabajo.

**Antes de gastar un dólar, lee esto:** la corrida del Gate B se cortó porque **la cuenta de
Anthropic se quedó sin saldo**, no por el presupuesto ($2,22 de $15). La misma clave alimenta al
modelo que escribe el código, que consume mucho más que las mediciones. Ver el
[Apéndice H — presupuesto y saldo](#apéndice-h--presupuesto-saldo-y-cómo-no-quedarse-a-medias).

**Los prompts listos para copiar y pegar de estos tres pasos están en el Apéndice G**, al final,
bajo `Fase 5b`, `Medición de v3` y `Fase 7`.

---

## Cómo usar este documento

Eres el modelo asignado a **una** fase. Nadie te va a dar el contexto que produjo este plan:
está todo aquí y en el Apéndice.

**Lectura obligatoria antes de empezar, en este orden:**

1. Este documento completo, incluido el **Registro de hallazgos de implementación** al final:
   contiene correcciones de fases anteriores que pueden invalidar lo que lees arriba. Si una
   sección está marcada `⚠️ revisado en I-NN`, la entrada `I-NN` gana.
2. [AGENTS.md](../../AGENTS.md) y el `AGENTS.md` con scope de cada directorio que toques
   (`app/services/rag/`, `app/prompts/`, `app/services/bedrock/`, `test/`).
3. `docs/ACTIVE_ARCHITECTURE.md` y `docs/RAG_SEGURIDADES_STATUS.md`.
4. `docs/rag/hallazgos_gate_piloto.md` (H-01…H-05, hallazgos abiertos de la Fase 2 anterior).
5. [`docs/rag/gate_a_medicion_topologia.md`](gate_a_medicion_topologia.md) — la medición real de
   T1 sobre las 98 páginas, con **todas** las aristas revisadas una a una con visión (23 en el
   Gate A, las 19 vigentes en el Gate A-bis), los defectos que hicieron fallar el primer gate y la
   **verdad-terreno de la Fase 8**. Si tu fase toca ingesta, geometría o evaluación, ese informe
   manda sobre los apéndices de aquí.
   ✅ **Actualizado por el Gate A-bis (I-26), y es un único documento** — se reescribió en el
   sitio, no hay informe nuevo. Sus §1, §2, §3, §4.1-4.5, §7 y §10 traen ya las cifras vigentes
   (19 aristas / 18 páginas / 100 % de precisión / 4,6 % de recall) y §4.6, §4.7 son límites
   nuevos. §5, §6, §8 y §9 —la verdad-terreno humana, los divisores, los títulos, las filas LED y
   los verbatims— no se tocaron: es la parte cara y sólo se hizo una vez.

**Reglas de la ejecución:**

- **Sólo tu fase.** Si ves algo roto en otra, se registra como hallazgo, no se arregla.
- **Un flag por fase, apagado por defecto.** Ninguna fase 1-5 cambia el comportamiento de
  producción al mergear.
- **`bin/rails test` + `bin/rubocop` verdes antes de entregar.** Base **actual**: 2187 runs / 0
  failures y 480 files / 0 offenses (tras la medición de la Fase 5b, I-47); cualquier fallo nuevo es tuyo.
  Actualiza esta cifra al cerrar tu fase: arrastró el 1987 de la Fase 0 hasta la Fase 5.
- **Sin dependencias nuevas.** HexaPDF, pdf-reader, ruby-vips e image_processing ya están en
  el Gemfile. Si crees necesitar una gema, es un hallazgo, no una decisión.
- **Nada nuevo bajo `bulk_chunks/`** salvo chunks y sus sidecars. Es el único prefijo que el
  data source de Bedrock indexa (chunking `NONE`: 1 `.txt` = 1 chunk del KB). Manifests,
  backups y cachés van fuera.
- **Al cerrar, actualiza este documento** siguiendo el *Protocolo de traspaso*.

**Invariantes que ninguna fase puede romper:**

| Invariante | Dónde vive |
|---|---|
| `$output_format_instructions$` es lo **último** del prompt de generación | `bedrock_rag_service.rb:905-933`; romperlo colapsa las respuestas en el "Sorry" canónico. Ya pasó tres veces |
| Sin `stop_sequences` en generación RAG | `AGENTS.md:156-162` |
| `section_identity == section_path.first` | Garantía de retrocompatibilidad de la Fase 4 |
| Máximo 1 etiqueta de sección prepuesta a los aliases de chunk | `chunk_merger_service.rb:154-159`, `CHUNK_ALIAS_LIMIT = 8` |
| Sin literales de fabricante/modelo/placa en `app/services/rag/*`, `bedrock_rag_service.rb`, `rag_retrieval_profile.rb` | `test/architecture/no_hardcoded_equipment_test.rb`, allowlist congelada que sólo puede encoger |
| Sin visión en runtime; el enriquecimiento visual es en ingesta | `docs/RAG_SEGURIDADES_BENCHMARK.md:109-115` |
| Las llamadas `Retrieve` internas no crean filas en `bedrock_queries` | `AGENTS.md:171-175` |

---

## Contexto

Smart_Deal está bloqueada para piloto porque los benchmarks de precisión no alcanzan umbral y
los muestreos aleatorios de 10 preguntas siguen mostrando imprecisiones. Se cerró la Fase 2
del Plan Definitivo (`2d6ea8b`, `9941f9e`, `12f7a51`; 1987 runs, 0 failures) y la imprecisión
de fondo persiste — señal de que se venía parcheando en el lugar equivocado.

La revisión humana del PDF SEGURIDADES identificó la sospecha correcta: no es un documento de
texto, son láminas con fotos de placas, componentes pequeños y **relaciones dibujadas**.

**El objetivo de este plan no es que la aplicación procese este documento.** Es dotarla de una
capacidad que hoy no tiene: **generar conocimiento con sentido desde documentos cuya
información es visual y relacional** — esquemas eléctricos, simbología, cableado, fotos de
placa con componentes anotados y enlazados entre sí, componentes pequeños que son parte de un
subconjunto. SEGURIDADES es el primer caso de prueba de esa capacidad, no su alcance.

---

## Diagnóstico: tres defectos independientes, todos en ingesta

### Defecto 1 — La ingesta descarta la geometría que ya está en el PDF

Verificado sobre `SEGURIDADES 1.1-1.pdf` (98 páginas, 960×540, export de PowerPoint):

1. **Las etiquetas son texto real con bounding boxes** (`pdftotext -bbox-layout`). Tabla
   completa de la página 3 en el **Apéndice A**.
2. **Las líneas guía son polilíneas vectoriales extraíbles.** Un
   `HexaPDF::Content::Processor` capturando `move_to`/`line_to` da 73 segmentos largos en la
   página 3: codos en L que **terminan en y≈242-248, exactamente sobre el corchete rotulado
   CONECTOR AI (x 305-385) o CONECTOR AG (x 638-784)**. Encadenando por extremos compartidos
   sale la arista etiqueta→conector. Código verificado en el **Apéndice B**.
3. **El patrón es general dentro del documento:** **80 de 98 páginas** tienen ≥10 segmentos
   largos *y* ≥3 imágenes pequeñas. 12 páginas con 0 segmentos (divisores). 0 sin imágenes.
   Censo en el **Apéndice C**.
4. **Nada de eso llega al modelo.** No hay rasterización, OCR ni extracción de layout en el
   repo (0 hits de textract/ocr/pdftoppm/poppler/rasterize).
   [pdf_page_splitter_service.rb](../../app/services/pdf_page_splitter_service.rb) parte la página en
   un PDF de una hoja y
   [batch_chunking_prompt.rb:502-512](../../app/prompts/batch_chunking_prompt.rb#L502-L512) la manda
   como bloque `document`. El modelo recibe las etiquetas **en orden de lectura**, que es lo
   que destruye la agrupación: `tmp/pdfs/seguridades.txt` muestra el aplanamiento literal —
   `CONECTOR AI  CONECTOR AG / LIMITADOR / FINAL …`.
   [page_image_density_analyzer.rb](../../app/services/page_image_density_analyzer.rb) sólo lee
   *dimensiones* de XObjects; `PdfImageDetector` sólo *presencia*.
5. **El contrato v7 entonces prohíbe adivinar, correctamente.**
   [batch_chunking_prompt.rb:310-335](../../app/prompts/batch_chunking_prompt.rb#L310-L335)
   (*"line position is not evidence"*) y
   [generation.txt:35-39](../../app/prompts/bedrock/generation.txt#L35-L39).

### Defecto 2 — El router nunca escala a visión para documentos visualmente complejos

[file_multimodal_router.rb:126-137](../../app/services/file_multimodal_router.rb#L126-L137) manda una
página a Opus 4.8 sólo si `text_layer_chars < 100 && image_area_ratio > 0.7`.

**Eso es un gate de "página escaneada", no de "complejidad visual".** Una lámina con dos fotos
de placa, 15 componentes fotografiados, etiquetas y líneas de relación —pero con títulos
tipeados— tiene miles de chars de capa de texto y **nunca lo cruza**. Resultado: las 98 páginas
de este documento fueron a Sonnet 4.6; **Opus 4.8 no se activó ni una vez**.

Es un defecto general, no una particularidad del PDF: cualquier documento técnico moderno
(export de PowerPoint/CAD, manual con capturas anotadas) cae en el mismo agujero. Y es
plausible que Opus, viendo la lámina, sí hubiera captado relaciones que Sonnet aplanó — no está
medido, y medirlo es el Gate B.

**El clasificador correcto ya existe y ya se paga.**
[page_relevance_filter.rb:409-419](../../app/services/page_relevance_filter.rb#L409-L419)
(`BatchFilter::HAIKU_BATCH_SYSTEM`) ya recorre cada página con Haiku en ventanas de ≤20 páginas
para decidir keep/drop. Ampliar **su schema JSON** para que en la misma llamada emita un
veredicto de complejidad visual cuesta ~0 tokens extra y es exactamente el triaje descrito: el
modelo barato decide, el caro sólo entra donde hace falta.

### Defecto 3 — Producción está dos contratos por detrás

Los 97 chunks indexados se parsearon con `field_records_v5` / `ingestion_path: web_v1`; el
código está en v7. Subir el contrato no re-parsea. **Toda mejora de prompt es inerte hasta
re-ingestar.** Además `section_identity` es una etiqueta **plana** (≤60 chars) cuando la
jerarquía real está impresa en tres niveles en el divisor (`ALJO` / `CONTROL LEVEL 1B` /
`ALTIUS`) más el subtítulo de página.

### Lo que NO es el problema

- **`AnswerSafetyProcessor` no rechaza esto.** `IDENTIFIER_PATTERN`
  ([:18-30](../../app/services/rag/answer_safety_processor.rb#L18-L30)) matchea `X…`, `CN-\d`, `B\d`,
  `C\d`, `[DLT]\d`, `LED-?\d` — **nunca `CONECTOR AI`/`AG`**. El guard ni se dispara. Lo único
  que rechaza este conocimiento es un párrafo del prompt. Verificado leyendo el patrón.
  ⚠️ **revisado en I-24:** sigue siendo cierto de `IDENTIFIER_PATTERN` (que no se tocó), pero
  desde la Fase 6a ya no es cierto del guard: un par de extremos digit-less se valida ahora
  contra las líneas `ACTION:` de la evidencia, sin vocabulario de equipo.
- **Retrieval.** `RagRetrievalProfile:13-39` documenta dos rechazos **medidos** de los tweaks
  obvios (top_k 6 bajó un caso de 5/7 a 0/7; 5 preguntas no rankean ni en top-20 porque el
  contenido no está). El input del embedding es el cuerpo del chunk escrito por la ingesta.
- **La audiencia del prompt.** `generation.txt` ya declara "technical field assistant for
  elevator technicians" y el de ingesta "Senior Elevator Systems Engineer". Acotar más no
  mejora nada: el fallo es evidencia ausente, no tono.
- **Las rúbricas.** Los 42 casos son controles negativos de alucinación y son la única prueba
  de que la relajación de la Fase 6 no filtró. Se congelan; la ampliación es aditiva.

> **El sistema se comporta como fue diseñado. El diseño está desnutrido, no roto.**
> Reingeniería **parcial y sólo en ingesta**.

---

## Arquitectura objetivo: matriz de capacidades por página

La generalidad no viene de un caso especial, viene de clasificar cada página por **la señal que
tiene disponible** y aplicar el motor correspondiente. Los cuatro tiers escriben en el **mismo
contrato v8**, así que retrieval y generación son agnósticos al motor que produjo el
conocimiento.

| Señal disponible | Tier | Motor | Coste | Salida |
|---|---|---|---|---|
| Texto plano estructurado, sin relaciones | **T0** | Sonnet 4.6 (como hoy) | bajo | chunks + `field_records` |
| Capa de texto **+** vectores (80/98 aquí) | **T1 geométrico** | Rails determinista, 0 LLM | ~0 | `TOPOLOGY_EDGE` `method: leader_line` ¹ |
| Imagen densa sin vectores / sin capa de texto | **T2 visión** | Opus 4.8 + prompt de relaciones sobre ráster + crops | **$0,0675-0,0796/página, medido** ² | `TOPOLOGY_EDGE` `method: vision` |
| Ambas señales | **T1 + T2** | T1 ancla, T2 reconoce; T1 gana en conflicto | medio | ambos, con procedencia distinguible |

¹ ⚠️ **revisado en I-09, en I-20 y confirmado con visión en I-26.** Que 80/98 páginas *tengan* la
señal no significa que T1 derive algo en ellas: medido con el derivador ya implementado, T1 emitía
alguna arista en 22 de 98 páginas (23 aristas). **Cerradas 2b y 3b y superado el Gate A-bis, la
cifra es 19 aristas en 18 de 98 páginas, las 19 verificadas correctas una a una.** El resto de la
relación dibujada de este documento **cae en T2**, y ésa es la cifra con la que hay que
dimensionarlo, no 80.

² ⚠️ **medido en I-34.** Ya no es una estimación: 3 páginas corridas en vivo con Opus 4.8 por API
directa dan $0,0675-0,0796 por página (≈5 400 tokens de entrada — página a 150 DPI más 11-15 crops a
200 DPI — y ≈1 700 de salida), es decir ~**$5,40** por las 80 páginas T2 de este documento. ⚠️
**precisado en I-38:** ése es el precio **siempre**. La visión sale por la Messages API directa
incluso cuando la ingestión que la rodea usa el Batch API, porque tiene que resolverse antes de
enviar el batch, mientras el binario de la página existe. El 50 % de descuento del Batch se lo
llevan las llamadas de chunking. Tener el descuento en visión exigiría un segundo batch propio para
T2 (~$2,70), que nadie ha construido.

**Complementariedad, no competencia.** T1 sabe *que* la etiqueta `LIMITADOR` está unida al
`CONECTOR AI` por una línea trazada, pero no sabe qué es la foto pequeña de 105×183 que está al
lado. T2 sí puede reconocerla. T1 aporta el **anclaje** (bbox de cada imagen pequeña y su
etiqueta adyacente); T2 aporta el **reconocimiento**. Eso es el caso "identificar visualmente
componentes pequeños que son parte de un subconjunto".

**T1 es verdad-terreno gratis para calibrar T2.** En las 80 páginas donde ambos aplican, las
aristas deterministas de T1 permiten medir y calibrar el prompt de visión de T2 sin trabajo
humano. Eso es lo que hace confiable a T2 en los documentos donde T1 no puede correr — y es la
clave de la generalidad. Es el Gate B.

⚠️ **revisado en el Gate A y confirmado en el Gate A-bis — esta premisa no se sostiene en este
documento.** Revisadas las 23 aristas una a una con visión: **4 eran falsas** (I-13, I-14) y las
19 correctas caen en 18 páginas y se reducen a **~15 pares distintos**. Tras 2b/3b, las 19 están
**limpias** (100 % de precisión, I-26) pero **siguen siendo 19**: el Gate A-bis arregló la mitad
"no está limpia" del problema y no tocó la mitad "es demasiado pequeña", que es la que decide.
La verdad-terreno útil de este documento la escribió el Gate A **a mano, con visión**: 153
relaciones en 11 páginas de 10 secciones.

**El triaje asigna el tier antes de parsear**, dentro de la llamada Haiku que ya existe, con un
tope de presupuesto que escala a Opus primero las páginas de mayor complejidad.

---

## Modelo recomendado por fase (para implementar)

Regla: el modelo barato hace el trabajo mecánico con especificación cerrada; el caro hace
juicio algorítmico, seguridad y visión.

| Fase | Qué es | Modelo | Por qué |
|---|---|---|---|
| 0a | `I18n.with_locale` en un `around_action` | **Haiku** | Un archivo, fix mecánico, verificación por suite |
| 0b | Guard de colisión de placas hermanas (H-03) | **Sonnet** | Toca una decisión de seguridad y una tabla de 36 casos |
| 1 | Triaje de clase de documento y complejidad | **Sonnet** | Extiende un schema y un router existentes; especificación cerrada |
| 2 | Extractor de geometría | **Sonnet** | API de HexaPDF verificada y snippet dado (Apéndice B); la trampa es la convención de coordenadas, cubierta por test |
| 3 | Derivador de aristas T1 | **Opus** | Algoritmo geométrico con guardas de correctitud; una arista falsa citada es el peor fallo del sistema |
| Gate A | Medición + verdad-terreno contra el PDF | **Opus** | Requiere visión para leer las páginas y comparar contra lo derivado |
| 2b | Texto rotado en el extractor (I-13) | **Sonnet** | Especificación cerrada y decisión ya tomada; se verifica con fixture |
| 3b | Guarda anti-ráster en el derivador (I-14) | **Opus** | Lógica de seguridad: una arista falsa citada es el peor fallo del sistema |
| Gate A-bis | Re-medición con la misma muestra | **Opus** | Requiere visión para comparar contra la página renderizada |
| 4 | Contrato v8 | **Sonnet** | Muchos archivos, hilado mecánico; invariantes cubiertos por test |
| 5 | Motor T2 visión | **Opus** | Diseño de prompt de extracción de relaciones + razonamiento visual |
| Gate B | T1 como verdad-terreno para calibrar T2 | **Opus** | Juicio comparativo e iteración de prompt |
| **5b-run** | Lanzar la corrida con teselas | **ninguno — hazlo tú en la terminal** | Es un comando. Pasarlo por un agente cuesta más en tokens del agente que la propia medición |
| **5b-juicio** | Juzgar las relaciones contra la lámina | **Opus** | Visión + criterio; es el trabajo caro y el que decide el veredicto. Sonnet aquí ahorra céntimos y arriesga el gate |
| **v3-medición** | Puntuar el prompt v3 | **Opus** | Mismo juicio visual; se puede encadenar con 5b-juicio en la misma sesión y compartir la lectura de láminas |
| 6a | Endurecimiento de `AnswerSafetyProcessor` | **Opus** | Lógica de seguridad; un falso negativo deja pasar una alucinación |
| 6b | Párrafo de `generation.txt` + controles negativos | **Sonnet** | El párrafo va escrito verbatim abajo; el trabajo son los tests |
| 7 | Script de shadow ingest | **Sonnet** | Guion operativo con invariantes explícitos |
| 7-go | Revisión del diff de 6 páginas y go/no-go | **Opus** | Juicio + visión contra el PDF antes del paso irreversible |
| 8 | Batería de eval ampliada | **Sonnet** | Los `required` se generan del digest, no se inventan |
| 9 | Promoción (re-apuntar el pin) | **Haiku** | Operativo |
| 10 | Diseño de foto-consulta (sin código) | **Sonnet** | Documento de diseño |

### Protocolo de traspaso entre fases (obligatorio)

Cada fase, al cerrar, **actualiza este mismo documento** antes de entregar:

1. Añade su entrada en **Registro de hallazgos de implementación**, con ID `I-NN`, siguiendo la
   convención de `docs/rag/hallazgos_gate_piloto.md`.
2. Si un hallazgo invalida una premisa de una fase posterior, **edita esa fase en el sitio** —
   tanto su sección bajo "Plan por fases" como, si existe, su prompt en el Apéndice G — y marca el
   cambio con `⚠️ revisado en I-NN`. **La columna "Impacto en fases posteriores" del Registro no
   es el traspaso, es sólo el índice de que hace falta uno.** Escribir ahí "Fase X: hacer Y" y no
   ir a editar la sección de la Fase X dice que hiciste el trabajo sin haberlo hecho — es el mismo
   fallo que I-23 registró para los commits, aplicado a la prosa en vez de al git log.
3. Si un umbral o número medido difiere de lo escrito aquí, gana el medido y se corrige el texto.
4. Marca la fase como cerrada en la **Tabla de estado de fases** y anota el commit.
5. **Antes de entregar, releé tu propia entrada del paso 1.** Por cada fase que nombra en su
   columna de impacto, abre esa sección (y su prompt si tiene uno) y confirma que el marcador
   `⚠️ revisado en I-NN` ya está escrito ahí — no en la memoria de que "ya lo anoté en algún
   lado". Si falta, es tu entrega la que está incompleta, no la de quien ejecute esa fase después.

La fase siguiente lee el documento actualizado, no el original.

### Tabla de estado de fases

| Fase | Estado | Flag | Commit | Cerrada por |
|---|---|---|---|---|
| 0a | cerrada | — | e187323 | I-01 |
| 0b | cerrada | — | 72fc7ee | I-02 |
| 1 | cerrada | `INGESTION_VISUAL_TRIAGE_ENABLED` | 2f0bfd3 | I-04, I-05, I-06 |
| 2 | cerrada | — (offline) | 09c813b | I-07, I-08 |
| 3 | cerrada | — (offline) | ed8bd56 | I-09, I-10, I-11, I-12 |
| Gate A | **NO SUPERADO** — informe entregado | — | f7aa592 | I-13 … I-18 |
| 2b | cerrada — cierra I-13 (parcialmente: ver I-28) | — (offline) | f4ab397 | I-19 |
| 3b | cerrada — cierra I-14 | — (offline) | 1cb789b | I-20, I-21, I-22 |
| Gate A-bis | **SUPERADO** — 19/19 correctas, 0 incorrectas, todas revisadas con visión | — | 582ede3 | I-26 … I-29 |
| 4 | cerrada — mergeada con el flag apagado (opción B) | `INGESTION_LAYOUT_DIGEST_ENABLED` | 9f9d611 | I-31, I-32, I-33 |
| 5 | cerrada — mergeada con el flag apagado; **las dos rutas**, tras corregir I-31 | `INGESTION_VISION_TIER_ENABLED` | 2b3ff19 + 396b334 | I-34 … I-38 |
| Gate B | **EJECUTADO — NO SUPERADO en relaciones (88,2 %, LI 81,6 % < 85 %), SUPERADO en identidad de componente (38/38, LI 92,4 %). Degradación aplicada y, tras I-47, permanente** | `INGESTION_VISION_TIER_RELATIONS_ENABLED` (nuevo, apagado) | 4a3f62e | I-39 … I-43, I-47 |
| 5b | **MEDIDA — HIPÓTESIS REFUTADA.** 278 relaciones juzgadas: 88,49 %, LI **84,14 %** < 85 %. El tipo C no se mueve sobre las mismas páginas (81,5 % → 81,0 %) y los tipos A y B empeoran. Flag **apagado**, y así se queda | `INGESTION_VISION_TIER_ZOOM_TILES` (apagado) | 5554893 (código) + 1d1fdb9 (medición) | I-44, I-45, I-47, I-48 |
| 6a | cerrada | — | 1ecd41c | I-24, I-25 |
| 6b | cerrada | — | 82093a8 | I-30 |
| 7 | **AUTORIZADA — pasos 1 y 2 hechos, sin ejecutar contra AWS.** Decisión #6 resuelta el 2026-08-02: opción (a). Script escrito y **revisado (I-49: 4 defectos corregidos, 18 runs / 0 failures)**. Siguiente: **PASO 3**, 6 páginas, lo corre el dueño. ⚠️ I-49 avisa de que la visión no aporta ningún registro al chunk — decidir el coste del PASO 5 tras el go/no-go | `INGESTION_VISION_TIER_ENABLED` on · `..._RELATIONS_ENABLED` off · `..._ZOOM_TILES` off | ⚠️ **sin commitear** — `script/shadow_ingest_v8.rb` y su test están sin trackear (punto 4 del Protocolo, mismo fallo que I-23) | I-49 (paso 2) |
| 8 | pendiente | — | | |
| 9 | pendiente | — | | |
| 10 | pendiente | — | | |

### Paso 0 — Publicar este plan en el repositorio

Este documento vive hoy en `~/.claude/plans/`, fuera del repo. Los modelos que ejecuten cada
fase no lo encontrarán ahí. **Primera acción antes de la Fase 0:** copiarlo a
`docs/rag/plan_conocimiento_visual.md` y commitearlo. A partir de ese momento **esa copia es la
canónica**: el Protocolo de traspaso se aplica sobre ella, y cada fase la actualiza en su propio
commit. Añadir el puntero en `docs/README.md` bajo las referencias RAG activas.

### Mapa de dependencias y paralelización

```
0a ──┐                      (independientes entre sí y de todo lo demás)
0b ──┤
     │
1  ──┼── (independiente de 2/3; sólo la Fase 5 la necesita)
     │
2  ──┴──▶ 3 ──▶ GATE A ──▶ 4 ──▶ 5 ──▶ GATE B ──┐
                              │                  │
6a ──▶ 6b ────────────────────┴──────────────────┴──▶ 7 ──▶ 8 ──▶ 9

10 ── (independiente, sólo documento)
```

⚠️ **revisado tras el Gate A (no superado) y de nuevo tras el Gate A-bis (superado).** El tramo
real desde aquí:

```
GATE A (fallido) ──▶ 2b ✅ ──▶ 3b ✅ ──▶ GATE A-bis ✅ ──▶ [decisión #4] ✅ ──▶ 4 ✅ ──▶ 5 ✅ ──▶ GATE B ──▶ 7
                     f4ab397     1cb789b      100 %, 0 falsas   opción B         9f9d611  2b3ff19     ↑
                                                                                                    AQUÍ
```

**2b antes que 3b, sin excepción:** 3b consume el contrato que 2b arregla y una de sus guardas
depende de la marca `rotated:`. **6a · 6b · 10 siguen siendo paralelizables** con todo esto: no
tocan ningún archivo de ingesta. La **Fase 8 ya no está bloqueada por el Gate A** — su verdad-terreno
se entregó completa en `gate_a_medicion_topologia.md` aunque el gate fallara, así que puede
escribirse en paralelo a 2b/3b, con la salvedad de que sus `required` de topología no existirán
hasta que haya aristas indexadas.

| Se puede hacer en paralelo | Motivo |
|---|---|
| 0a · 0b · 1 · 2 · 10 | Tocan archivos disjuntos y ninguna depende de otra |
| 6a · 6b junto a 2/3/4 | 6 es del lado de respuesta; 2-4 del lado de ingesta. Cero solape de archivos |
| — | **3 requiere 2** (consume su contrato de datos) · **Gate A requiere 3** · **4 requiere Gate A aprobado** · **5 requiere 1 y 4** · **7 requiere 4, 5 y 6** |

**Serializaciones obligatorias, no negociables:** nada entra a la Fase 4 sin el Gate A aprobado
(≥85 % de aristas correctas, 0 incorrectas) — **cumplido por el Gate A-bis**; nada entra a la
Fase 7 sin el Gate B cerrado y la Fase 6 mergeada — **y, desde la decisión humana #4 (opción B,
2026-08-01), tampoco sin la Fase 5 hecha: la 7 no se ejecuta con T1 solo**. **6a va siempre antes
que 6b** — el endurecimiento antes de la relajación, no al revés.

**Conflictos de archivo a vigilar** si se paraleliza: la Fase 1 y la Fase 2 tocan las dos
`page_image_density_analyzer.rb` (la 1 lee su salida, la 2 añade `images:`). Que la Fase 2 la
modifique y la 1 sólo consuma; si ambas escriben, hay merge manual y hallazgo.

⚠️ **revisado en I-05.** La Fase 1 terminó **sin tocar** `page_image_density_analyzer.rb` (el
conflicto de archivo no llegó a ocurrir): el segundo disparador geométrico del router necesitaba
datos (segmentos largos, imágenes pequeñas) que sólo `PdfLayoutExtractor` (Fase 2) formalizará,
así que se implementó un probe privado y no contractual directamente en
`file_multimodal_router.rb` (`FileMultimodalRouter#geometry_signal` + `SegmentCollector`
privado). Ver I-05 para el detalle y la decisión pendiente de si Fase 2 debe deduplicar esto
una vez exista el contrato de `PdfLayoutExtractor.extract`.

---

## Contratos de datos entre fases

Esto es lo que una fase entrega y la siguiente consume. **No lo cambies sin registrar un
hallazgo y editar la fase consumidora.**

### `PdfLayoutExtractor.extract(page_binary)` → Fase 2 produce, Fases 3 y 5 consumen

```ruby
{
  page_number: 3,
  media_box:   [0, 0, 960, 540],          # ancho/alto en unidades PDF
  words: [                                 # coordenadas HexaPDF, y desde ABAJO
    { text: "CONECTOR AI", bbox: [305.0, 236.0, 385.0, 250.0] },
    { text: "LIMITADOR",   bbox: [504.0, 155.0, 560.0, 168.0] },
    { text: "B", bbox: [781.3, 322.6, 790.3, 329.2], rotated: true }  # ⚠️ I-13/Fase 2b
  ],
  lines: [                                 # segmentos rectos, sin curvas
    { from: [332.2, 153.3], to: [332.2, 248.1] },
    { from: [333.3, 154.7], to: [252.4, 154.7] }
  ],
  rects:  [ { bbox: [x0, y0, x1, y1] } ],
  images: [                                # de PageImageDensityAnalyzer ampliado
    { name: "Image35", width: 1920, height: 1080, bbox: [...], size_class: :large },
    { name: "Image58", width: 105,  height: 183,  bbox: [...], size_class: :small }
  ],
  text_layer_chars: 1_842,
  image_area_ratio: 0.61
}
```

Reglas: **una sola pasada** del processor. `words` agrupa glifos en cadenas visualmente
contiguas, no en orden de lectura del stream. `lines` excluye segmentos de longitud
`|Δx|+|Δy| ≤ 20` (ruido de bordes y subrayados finos). Curvas (`curve_to`) se cuentan pero no
se emiten.

⚠️ **revisado en Fase 2b (cierra I-13).** `rotated:` es una clave **aditiva**: presente y `true`
sólo en las entradas cuyo glifo tiene la matriz de texto rotada (detectado por eje, no por el
signo del bbox agregado — ver el archivo); **ausente**, no `false`, en el resto. No cambia la
forma de las entradas no rotadas ni el orden del array. El `text` de una entrada `rotated: true`
**no está en orden de lectura** (I-13): la Fase 3b debe ignorarla como extremo de arista, nunca
citarla. De paso se corrigió `merge_into_words` para que un rótulo que cambia de tipografía a
mitad (p. ej. el divisor de la página 8, `CARLOS` → `SILVA`) ya no pierda el límite de palabra: la
tolerancia del hueco usa la altura **menor** de los dos glifos adyacentes, no sólo la del anterior.

### `TopologyEdgeDeriver.derive(layout)` → Fase 3 produce, Fase 4 consume

```ruby
[
  { from: "LIMITADOR", to: "CONECTOR AI", method: :leader_line,
    evidence: "polilínea (485.6,154.9)->(405.2,154.1)->(405.8,248.1) une LIMITADOR (x 504-541, y 154-161) con CONECTOR AI (x 316-382, y 231-240)",
    chain: [[485.6,154.9],[405.2,154.1],[405.8,248.1]] }
]
```

⚠️ **revisado en I-09 e I-11.** El ejemplo de arriba es ahora la salida **real y verificada** de
la página 3; el que estaba escrito aquí antes (`(332.2,153.3)->(332.2,248.1)->(252.4,154.7)`) era
ilustrativo y geométricamente imposible — esos tres puntos no forman una cadena en el PDF. Dos
cambios de contrato, ambos en I-11: (a) la redacción de `evidence` es `… une X (bbox) con Y
(bbox)`, no "termina en el corchete rotulado …" — el derivador no detecta corchetes; (b) `from`
y `to` están ordenados **geométricamente** (el extremo más abajo en la página primero) y **no son
una afirmación de dirección**: la geometría no dice cuál extremo es el componente y cuál el
conector, así que la Fase 4 no debe presentar la flecha como direccional.

Reglas: si una etiqueta no resuelve, **no aparece en el array**. Sin entradas parciales, sin
`nil`, sin `confidence` numérica. El array vacío es una salida válida y frecuente (12 páginas
divisoras) — y, medido en I-09, también en **76 de las 98 páginas**.

### `VisionTopologyExtractor.derive(page_binary, layout:, …)` → Fase 5 produce, Gate B y Fase 7 consumen

```ruby
#<struct Result
  edges: [
    { from: "32", to: "CERROJOS CABINA", method: :vision,
      evidence: "conductor naranja que sale de la borna 32 y llega al gráfico rotulado CERROJOS CABINA" }
  ],
  components: [
    { label: "SOBRECARGA", canonical_component: "unidad de control de carga",
      evidence: "rótulo MICELECT MWR-4 visible en la foto" }
  ],
  crop_count: 14, input_tokens: 5570, output_tokens: 2069>
```

Reglas: `edges` tiene **exactamente** la forma que consume la Fase 4 (`from`/`to`/`method`/
`evidence`, sin `chain`) y se concatena al array de T1 en el mismo `page_result[:topology_edges]`;
`method` es siempre `:vision`. Igual que en T1, **`from`/`to` no son una dirección** (I-11) **ni son
exhaustivos** (I-29), y una etiqueta que no resuelve simplemente no aparece: `[]` es salida válida.
A diferencia de T1, un extremo **puede no tener ninguna letra** — los números de borne impresos
dentro del ráster son justo lo que este tier existe para leer (I-15). `components` **no** se
renderiza en ningún chunk en esta fase: existe para que el Gate B pueda medir la capacidad
no-relacional a la que puede degradar T2 si su precisión de relaciones no alcanza umbral.
`crop_count`/`input_tokens`/`output_tokens` son la medición de coste, duplicada en la línea de log
`vision_topology_page`.

**Cómo cruza el límite asíncrono (I-37).** En la ruta que producción usa
(`ManualBatchIngestionService`), las aristas de **los dos** tiers se derivan en `submit!` —mientras
los binarios de página siguen en disco— y se devuelven como `page_topology_edges:
{ página => [arista, …] }`. `SubmitManualBatchJob` las persiste en la columna `jsonb` del mismo
nombre en `web_manual_batches`, e `IngestManualBatchResultsJob` las lee horas después y las adjunta
al `page_result` de cada página bajo la clave `topology_edges` que `ChunkMergerService` ya consumía.
**Al volver de JSONB las claves son strings y `method` es un string** (`"vision"`, no `:vision`);
`BatchResultsParserService` acepta ambas formas y hay test de eso. Con los dos flags apagados la
columna queda vacía y el cuerpo del chunk es byte-idéntico.

### `PageLayoutDigest.render(layout, edges)` → Fase 2/3 producen, Fase 4 consume

Texto plano, **≤400 tokens**, en contenido de **usuario**. Sólo: aristas resueltas, bboxes de
etiquetas que participan en una arista o en una fila de tabla, e inventario de imágenes con su
`size_class` y bbox. Sobre el tope ⇒ devolver `nil` y loguear. **No es un volcado de words.**

### Veredicto de triaje → Fase 1 produce, Fase 5 consume

Campos añadidos por página al JSON que ya devuelve `BatchFilter`:
`visual_complexity` (`none|moderate|high`), `has_visual_relations` (bool),
`component_count` (entero).

---

## Plan por fases

Decisión tomada: **medir antes de gastar**. Las fases 2-3 son offline, coste ~0, riesgo 0, y
producen la evidencia dura del Gate A.

### Fase 0 — Correcciones de bajo riesgo, independientes · Haiku (0a) / Sonnet (0b)

Cierra las dos decisiones abiertas de la Fase 2 anterior.

**0a · H-05 (suite dependiente del orden).**
[locale_switchable.rb:17](../../app/controllers/concerns/locale_switchable.rb#L17) asigna
`I18n.locale` global en un `before_action` sin restaurar; con hilos Puma reutilizados
(`RAILS_MAX_THREADS=5`) se filtra fuera de la request. Es el único `I18n.locale =` sin scope del
repo; todo lo demás ya usa `I18n.with_locale`. Fix:
`around_action { |_, blk| I18n.with_locale(resolved, &blk) }`.

*Definición de terminado:*
- [x] `locale_switchable.rb` usa `around_action` + `I18n.with_locale`; ninguna asignación global
- [x] `bin/rails test` **9 veces seguidas**, 0 failures (el síntoma era 1 de 9 con 7 fallos en
      `document_overview_responder_test.rb` esperando `"Documento:"` y recibiendo `"Document:"`)
- [x] `bin/rubocop` limpio
- [x] H-05 marcado cerrado en `docs/rag/hallazgos_gate_piloto.md`

**0b · H-03 (hueco de seguridad).** `BoardHeading.mentioned?("EDEL-K3 …", "… EDEL-K2 …")` es
`true`: `word_match?` acepta 4 chars de prefijo común y las hermanas con guion comparten seis.
Desde la Fase 2 anterior eso decide "responder en vez de preguntar"
([ambiguous_model_responder.rb:113-137](../../app/services/rag/ambiguous_model_responder.rb#L113-L137))
⇒ con una sola hermana recuperada el técnico recibe respuesta **sobre la placa equivocada**.

**Fix sin tocar `word_match?`**: capa de rechazo `sibling_conflict?` dentro de `mentioned?` — si
un token de la etiqueta y uno de la pregunta comparten raíz pero difieren en sufijo, exigir
match exacto de token. `word_match?` no se modifica para que la tabla de 36 casos siga verde.

*Definición de terminado:*
- [x] `mentioned?("EDEL-K3 …", "… EDEL-K2 …") == false`, con test
- [x] `mentioned?("EDEL-K3 …", "… EDEL-K3 …") == true`, con test
- [x] Los 36 casos de `test/services/rag/board_heading_test.rb` intactos, sin editar aserciones
- [x] `test/services/rag/ambiguous_model_responder_test.rb`: con una sola hermana recuperada y
      la pregunta nombrando la otra, se devuelve **menú**, no respuesta
- [x] Suite completa + rubocop verdes; H-03 cerrado en el libro de hallazgos

**Housekeeping:** `.claude/settings.json` sigue modificado desde la Fase 0 original — commit o
revert, y anotarlo.

### Fase 1 — Triaje de clase de documento y complejidad visual · Sonnet

La palanca de generalidad. **No añade ninguna llamada LLM.**

- **Extender el schema de la llamada Haiku que ya corre**
  ([page_relevance_filter.rb:409-419](../../app/services/page_relevance_filter.rb#L409-L419)). Hoy
  devuelve `{"pages":[{"page":N,"keep":bool,"reason":"…"}]}`. Añadir por página:
  `visual_complexity` (`none|moderate|high`), `has_visual_relations` (bool: ¿hay líneas,
  llamadas o flechas que enlacen elementos entre sí?), `component_count` (imágenes pequeñas
  rotuladas). Instrucción: **clasificar, no describir** — el coste está en los tokens de salida.
  La decisión `keep`/`drop` actual **no cambia de semántica**; si cambia, es un hallazgo.
- **Nuevo** `app/services/document_class_profile.rb`: agrega los veredictos de página a una
  clase de **documento** (`text_manual | visual_technical | mixed | photo_set`) y fija
  presupuesto y tiers por defecto. Se apoya en el `Result` que
  [file_multimodal_router.rb](../../app/services/file_multimodal_router.rb) ya devuelve.
- **Corregir el gate del router** (`route_page`, :126-137). El gate actual
  (`text_chars < 100 && ratio > 0.7`) se **conserva** como detector de página escaneada, y se le
  añade un segundo disparador de complejidad visual: **polilíneas presentes Y ≥N imágenes
  pequeñas**, o `visual_complexity: high` del triaje. Con eso una lámina con títulos tipeados sí
  escala. Fijar N con el censo del Apéndice C, no a ojo.
- **Tope de presupuesto explícito.** El triaje ordena las páginas por complejidad y el router
  escala a Opus sólo hasta una fracción configurable
  (`ContractualLimits::MANUAL[:max_opus_page_fraction]`, hoy `1.0` — fijar un valor real). El
  resto va a Sonnet.
- Flag: `INGESTION_VISUAL_TRIAGE_ENABLED`, misma forma que los `app/services/rag/*_flag.rb`.

*Definición de terminado:*
- [x] Tests offline con respuestas Haiku dobladas: schema ampliado parseado, campos ausentes
      degradan a `visual_complexity: :none` sin excepción
- [x] Test de que con el flag apagado el routing es **byte-idéntico** al actual
- [x] Test de que el tope de fracción se respeta y escala por orden de complejidad descendente
- [x] **Entregable numérico**: clasificación de las 98 páginas por tier + **proyección de coste**
      de cada fracción de escalada (0 %, 25 %, 50 %, 100 %), en
      `docs/rag/triaje_visual_medicion.md`. **Sin ese número el flag no se activa.**
- [x] Suite + rubocop verdes (2033 runs / 0 failures; 462 files, 0 offenses en los archivos de
      esta fase — ver I-04/I-05/I-06 para las decisiones de diseño no explícitas en el plan)

### Fase 2 — Extractor de geometría (offline, impacto cero) · Sonnet

- **Nuevo** `app/services/pdf_layout_extractor.rb` — **un único**
  `HexaPDF::Content::Processor` que en **una sola pasada** captura cajas de glifos
  (`decode_text_with_positions`) y `move_to`/`line_to`/`append_rectangle`. Un procesador, no dos.
  Código base verificado en el **Apéndice B**.
- **Nuevo** `app/services/page_layout_digest.rb` — serializador acotado en tokens.
- **Modificar** `page_image_density_analyzer.rb`: extender `compute_image_area` (:64-88) para
  devolver también `images: [{name:, width:, height:, bbox:, size_class:}]`. ⚠️ revisado en I-07:
  no son ~6 líneas — el `bbox` de posición requiere el CTM vigente en cada operador `Do`, que el
  recorrido de `Resources` no tiene. El `bbox` es lo que después permite a T2 recortar cada
  componente y a T1 anclarlo a su etiqueta. **No cambiar la forma de retorno existente** —
  añadir la clave; `PageRelevanceFilter` y `FileMultimodalRouter` la consumen hoy.

**Convención de coordenadas fijada: todo en el sistema de HexaPDF (y desde abajo).** `pdftotext`
es top-down; mezclarlos es el bug obvio de esta fase. Conversión: `y_hexapdf = alto − y_pdftotext`
(en la página 3, `CONECTOR AI` está en y=298 top-down = **y≈242 bottom-up**). Test explícito.

*Definición de terminado:*
- [x] `PdfLayoutExtractor.extract` devuelve exactamente el contrato de datos de arriba
- [x] Test sobre un PDF fixture de 3 páginas comprometido en `test/fixtures/files/`
      (`pdf_layout_extractor_sample.pdf`)
- [x] Test explícito de convención: una etiqueta conocida tiene `y` bottom-up, y el test falla si
      alguien la invierte
- [x] Test de que `PageLayoutDigest.render` devuelve `nil` sobre el tope de 400 tokens
- [x] Test de que `PageImageDensityAnalyzer` mantiene sus claves previas
- [x] Nada del código de producción invoca aún el extractor (grep que lo demuestre) — cubierto por
      test, no sólo manual
- [x] Suite + rubocop verdes (2033 runs / 0 failures; 462 files, 0 offenses) — ver I-07/I-08

### Fase 3 — Derivador de aristas T1 (offline) · Opus

- **Nuevo** `app/services/topology_edge_deriver.rb`: encadena polilíneas por extremos compartidos
  y resuelve la etiqueta de destino.

**Guardas de correctitud** (una arista falsa citada es el peor fallo posible de un sistema de
seguridad):
- el extremo terminal debe caer **dentro del bbox de una etiqueta impresa** (+ tolerancia
  explícita y justificada, no mágica);
- cadena de ≤4 segmentos;
- exactamente una etiqueta en cada extremo;
- **ambiguo ⇒ no emitir nada.** La negativa de hoy es correcta ahí.

**`method: column_proximity` no se implementa.** Una arista débil en el cuerpo del chunk será
recuperada y citada, y el calificador `method:` es lo primero que se pierde al parafrasear. Sólo
`leader_line`. El enum queda abierto a `vision`.

⚠️ **revisado en I-09 y en I-20.** Las cuatro guardas de arriba resultaron necesarias pero **no
suficientes** contra la geometría real: hicieron falta tres rechazos más en la Fase 3 (unión T,
etiqueta que la cadena *atraviesa*, y texto que no es un nombre) y **dos más en la Fase 3b**
(etiqueta a la que otra etiqueta impresa gana en cercanía a la imagen sobre la que muere el
extremo, y etiqueta rotada), cada uno con su contraejemplo medido. Además
las líneas guía de este documento son en su mayoría **bucles** que salen de un terminal del
conector y vuelven a otro del mismo conector, con el componente en el medio: ambos extremos
resuelven a la misma etiqueta y no se emite nada. Detalle y cifras en I-09.

*Definición de terminado:*
- [x] Fixture página 3: las aristas resueltas se comparan contra el **Apéndice D** — 2 aristas
      (`FINALES`↔`CONECTOR AI`, `LIMITADOR`↔`CONECTOR AI`), ambas en la lista humana de AI
- [x] **Caso fixture #1 — `ACUÑAMIENTO`:** resuelve a la salida **(c) ninguna arista**, y por
      evidencia, no por descarte: ningún extremo de cadena cae dentro de la tolerancia de esa
      etiqueta (la única línea cercana la *pasa* a 6.4 pt). La proximidad en x nunca se consulta.
      Aserción explícita en `topology_edge_deriver_test.rb`
- [x] Fixture de **cadena mala conocida** que debe resolver a **cero** aristas (`known_bad_layout`:
      cadena de 5 segmentos, bifurcación, bucle a su propia etiqueta, unión T, cable que corre por
      debajo de la etiqueta que reclamaría, y fila de números de borne)
- [x] Fixtures de las páginas 17 / 32 / 63 (secciones distintas), aristas revisadas a mano contra
      la página renderizada: 63 → 1 arista correcta; 17 y 32 → `[]` correcto (ver I-09)
- [x] Test de que una página divisora (sin segmentos) devuelve `[]` sin excepción (página 2 real)
- [x] Suite + rubocop verdes (2056 runs / 0 failures; 464 files, 0 offenses); nada en producción
      invoca el derivador, cubierto por test

### ⛔ Gate A — Medición (entregable de las fases 2-3) · Opus

Correr extractor + derivador sobre las 98 páginas y escribir
`docs/rag/gate_a_medicion_topologia.md` con:

- aristas resueltas por página y total; páginas con 0 aristas y **por qué** (divisor, sin
  vectores, ambigüedad rechazada);
- **tasa de acierto contra lectura humana** en ≥6 páginas de secciones distintas, incluida la 3
  (verdad-terreno en el Apéndice D). Leer las páginas con visión y comparar, no asumir;
- `section_path` de 3 niveles derivado de las 12 páginas divisoras, contra el Apéndice E;
- filas de tabla LED con su agrupación;
- **cuántas páginas quedan sin cobertura T1** (dimensiona T2);
- resolución del caso `ACUÑAMIENTO`.

⚠️ **revisado en I-09.** La Fase 3 ya corrió extractor + derivador sobre las 98 páginas como
control propio: **23 aristas en 22 páginas**; las otras 76 devuelven `[]`. De esas 23, las **9 que caen en 8
páginas (3, 11, 12, 14, 52, 63, 93, 95) se revisaron a mano con visión** contra la página
renderizada y **0 son incorrectas**; 17 y 32 se revisaron y su `[]` es correcto. Eso **no sustituye al
Gate A**: falta la tasa contra lectura humana en ≥6 páginas *completas* (cuántas de las aristas
que un humano ve quedan sin derivar, que aquí es la mayoría), el `section_path`, las filas LED y
el dimensionado de T2. Punto de partida, no entregable.

**Umbral para continuar: ≥85 % de aristas correctas y 0 incorrectas en la muestra revisada.**
Si no se alcanza, **parar y registrar el hallazgo**; no seguir a la Fase 4. Este entregable es
además la verdad-terreno de la Fase 8, así que no se desperdicia si se para aquí.

⛔ **EJECUTADO — NO SUPERADO.** Informe en
[gate_a_medicion_topologia.md](gate_a_medicion_topologia.md). Medido sobre las 98 páginas: 23
aristas en 22 páginas; **las 23 revisadas una a una con visión sobre la página rasterizada**;
**4 incorrectas** (págs. 56, 61, 67, 97). Precisión 63,6 % en la muestra de 11 páginas / 10
secciones y 82,6 % sobre el documento entero; recall 7 de 153 relaciones humanas ≈ **4,6 %**. Las
tres condiciones del umbral fallan. **La Fase 4 no queda autorizada.** Las 4 aristas falsas se
reducen a dos defectos acotados, ninguno de la Fase 4: **I-13** (la Fase 2 rompe el texto rotado
90°) e **I-14** (la guarda de unicidad de la Fase 3 es ciega ante bornes rasterizados). Ver
también I-15 (los bucles no eran el mecanismo dominante), I-16 (bajar el corte de ruido empeora
la cobertura, contra lo que suponía I-10), I-17 (`section_path` son 2 niveles, no 3) e I-18
(`ACUÑAMIENTO` y la corrección del Apéndice D).

✅ **Reintentado y superado como Gate A-bis** tras cerrar I-13 e I-14: 19 aristas en 18 páginas,
**19/19 correctas, 0 incorrectas**, mismas 11 páginas de muestra, mismo guion (I-26). El informe
enlazado es **uno solo** y ya trae las cifras vigentes; lo de arriba es el estado del primer
intento.

---

### ⚑ Ruta de remediación tras el Gate A fallido (leer antes de tocar nada)

El Gate A no se superó por **4 aristas falsas de 23**, y las cuatro se reducen a **dos defectos
acotados, con contraejemplo medido y página de fixture identificada**: I-13 (texto rotado, Fase 2)
e I-14 (guarda de unicidad ciega ante rásters, Fase 3). No es un fallo de diseño del plan; es un
fallo de dos implementaciones concretas.

**El orden es obligatorio y no negociable: 2b → 3b → Gate A-bis → (decisión humana #4) → Fase 4.**
Los cuatro pasos están hechos: la decisión se respondió el 2026-08-01 con la **opción B**.
2b va antes que 3b porque 3b consume el contrato que 2b arregla, y porque una de las guardas de 3b
depende de saber qué es texto rotado y qué no.

✅ **2b, 3b y el Gate A-bis cerrados.** El derivador emite hoy **19 aristas en 18 páginas**, las
cuatro falsas resuelven a `[]`, no aparece ninguna nueva, y las 19 se revisaron una a una con
visión después del cambio: **19/19 correctas, 0 incorrectas — gate superado** (I-26). El informe
`gate_a_medicion_topologia.md` ya está reescrito con esas cifras. **Lo único que queda de este
tramo era la decisión humana #4, y está respondida: opción B (2026-08-01).** La Fase 4 se
implementa y se mergea con el flag apagado; la Fase 7 espera a T2 y al Gate B.

**Lo caro ya está hecho y no se repite.** La verdad-terreno humana —153 relaciones leídas con
visión en 11 páginas de 10 secciones, la página 3 completa y corregida, los 18 divisores, los 98
títulos, 272 filas LED y 14 verbatims— está escrita en
[gate_a_medicion_topologia.md](gate_a_medicion_topologia.md). El Gate A-bis **reusa esa muestra y
esos guiones**; sólo vuelve a medir.

| Paso | Qué es | Modelo | Por qué ese modelo |
|---|---|---|---|
| 2b | Texto rotado 90° en `PdfLayoutExtractor` (I-13) | **Sonnet** | Especificación cerrada, dos opciones y la decisión ya tomada abajo; se verifica con fixture |
| 3b | Guarda anti-ráster en `TopologyEdgeDeriver` (I-14) | **Opus** | Lógica de seguridad: una arista falsa citada es el peor fallo del sistema. Es la misma razón por la que la Fase 3 era Opus |
| Gate A-bis | Re-medición con la misma muestra y los mismos guiones | **Opus** | Requiere visión para comparar contra la página renderizada |

### Fase 2b — Texto rotado en `PdfLayoutExtractor` (cierra I-13) · Sonnet

**Decisión ya tomada, no la reabras: se descarta, no se rescata.** Un rótulo rotado se marca y la
Fase 3 no lo usa nunca como extremo de arista. Rescatar el orden de lectura correcto es más
trabajo, más riesgo, y **no compra cobertura** — los bornes que importan están rasterizados
(I-15), no rotados. Lo que compra descartarlos es eliminar dos citas falsas.

- Detectar en `build_words` el glifo con matriz de texto rotada. Señal barata y ya disponible:
  `bbox` con `x0 > x1` o altura ~0. Fijar el criterio con los datos de la página 61, no a ojo.
- Añadir `rotated: true` a esas entradas de `words`. **Es una clave nueva, aditiva**: no cambies
  la forma de las entradas existentes ni el orden del array — la Fase 3 y la 5 consumen el
  contrato tal cual.
- Arreglar de paso el espacio perdido cuando el rótulo **cambia de tipografía a mitad**
  (`CARLOS SILVA` → `CARLOSSILVA`, divisor de la página 8). Es el mismo `merge_into_words`.
- Actualizar el bloque de contrato de datos de este documento con la clave nueva.

*Definición de terminado:*
- [x] Fixture con texto rotado 90° comprometido en `test/fixtures/files/`; test de que sus
      entradas llevan `rotated: true` y las horizontales no
- [x] Test de que ninguna entrada de `words` sale con `bbox` invertido (`x0 > x1`) ni de altura 0
- [x] Test de que un rótulo con cambio de tipografía interno conserva su espacio
- [x] Test de que las claves y el orden previos de `words` no cambian
- [x] Suite + rubocop verdes; nada de producción invoca el extractor todavía (2061 runs / 0
      failures; 469 files, 0 offenses) — ver I-19

### Fase 3b — Guarda anti-ráster en `TopologyEdgeDeriver` (cierra I-14) · Opus

El comentario de `TERMINAL_TOLERANCE_PT` ya dice lo correcto: *lo que hace segura la holgura no es
la distancia, es la unicidad*. El defecto es que **la unicidad se evalúa sólo sobre texto**, y en
este documento el competidor legítimo suele ser un ráster. Hay que darle al derivador una señal de
"aquí hay un rival que no puedo leer".

- **Guarda nueva:** si el extremo de la cadena cae **dentro del `bbox` de una imagen** y la
  etiqueta candidata cae **fuera de esa imagen**, no emitir. El extremo está sobre un gráfico que
  probablemente lleva su propio rótulo impreso dentro; la etiqueta de al lado no es su nombre.
  `images[].bbox` existe en el contrato de la Fase 2 desde I-07 y **hoy no se usa**.

  ⚠️ **revisado en I-20 — esta redacción literal mata dos aristas correctas y hubo que medir la
  frontera.** Cada página de este documento lleva dos imágenes de fondo a página completa, así que
  "el extremo cae dentro de una imagen" es cierto en el 100 % de los casos, y en las págs. 3 y 63
  la etiqueta correcta cae **fuera** del gráfico que rotula. La regla implementada, medida contra
  las seis páginas: **ninguna otra etiqueta impresa con otro nombre puede estar más cerca de esa
  imagen que la candidata**. Subsume la redacción original (una etiqueta dentro de la imagen tiene
  distancia 0 y nadie la supera), vuelve inertes las imágenes de fondo, y separa los cuatro casos
  con margen medido.
- **Guarda nueva:** ignorar como extremo cualquier etiqueta con `rotated: true` (Fase 2b).
- Contraejemplos que deben pasar a `[]`, cada uno con su fixture y su aserción explícita:
  **pág. 56** (`PISO SUPERIOR -> CC2`), **pág. 97** (`PUERTAS FRONTALES -> PESTLLOS TECHO CABINA`),
  **pág. 61** (`CERRADURAS EXTERIORES -> B`), **pág. 67** (`PUERTAS EXTE. -> SE`).
- Y las que **no** pueden romperse: las 19 correctas siguen saliendo. Las más expuestas a la
  guarda nueva son **pág. 3** (`LIMITADOR ↔ CONECTOR AI`, el extremo cae sobre la foto del
  limitador) y **pág. 63** (`ALUMBRADO CABINA ↔ J12`, el extremo cae sobre la lámpara). Si la
  guarda las mata, está mal formulada: la diferencia es que ahí la etiqueta **rotula esa misma
  imagen**, mientras que en la 56 y la 97 rotula otra cosa. Mídelo, no lo supongas.
- **No** cambies `TERMINAL_TOLERANCE_PT`. Está medido en I-09 y bajarlo mata aristas correctas.
- **No** toques el corte de ruido de la Fase 2 ni `MAX_CHAIN_SEGMENTS`: I-16 midió que ninguno de
  los dos compra cobertura y que bajar el corte de ruido la **empeora**.
- Registrar el delta: cuántas de las 23 sobreviven y cuántas aristas nuevas aparecen, si alguna.

*Definición de terminado:*
- [x] Las 4 aristas falsas del Gate A resuelven a `[]`, con fixture y aserción por cada una
      (págs. 56, 61, 67 y 97 añadidas al fixture de layouts reales; dos aserciones por página —
      la arista ausente y la geometría impresa que la hacía falsa)
- [x] Las 19 correctas siguen emitiéndose, con aserción explícita para las págs. 3 y 63
      (medido: 19 aristas en 18 páginas, **0 aristas nuevas**)
- [x] `TERMINAL_TOLERANCE_PT`, `LINE_NOISE_MAX_MANHATTAN_PT` y `MAX_CHAIN_SEGMENTS` sin tocar
- [x] Suite + rubocop verdes (2081 runs / 0 failures; 469 files, 0 offenses); nada de producción
      invoca el derivador, cubierto por test — ver I-20/I-21/I-22

### ✅ Gate A-bis — Re-medición · Opus — **SUPERADO (2026-08-01, I-26)**

> **Resultado, para no volver a medirlo:** 19 aristas en 18 páginas, **19/19 correctas, 0
> incorrectas**, las 19 revisadas con visión sobre el render a 150 dpi. En la muestra congelada de
> 11 páginas: 7 aristas, **7/7 correctas**, y 56/61/67/97 en `[]`. Precisión 63,6 % → **100 %**;
> **recall sin moverse: 4,6 %**. Suite y linter verdes (2090 runs / 0 failures; 469 files / 0
> offenses). Informe reescrito en el sitio; §2, §3.1 y las cifras derivadas ya no son las del
> Gate A. Tres límites conocidos nuevos o ampliados, ninguno una arista falsa: **I-27** (`bbox`
> inflado por espacios sin tinta: 1 de las 19 se emite por eso), **I-28** (`CARLOS SILVA` sigue
> roto: el arreglo de 2b no aplica al PDF real) e **I-29** (3 de las 19 omiten dispositivos
> intermedios de la serie).
>
> **Herramienta añadida:** `script/gate_a/zoom.py` — una arista por imagen, render limpio junto al
> derivado, polilínea amarilla y `bbox` de las etiquetas citadas en cian. `overlay.py` dibuja en
> magenta y varias láminas trazan **cables magenta**; sin separar arista por arista y cambiar de
> color, la revisión de las págs. 3, 39 y 94 no es concluyente y I-29 no se ve.
>
> **Lo que este gate por sí solo no autorizaba: la Fase 4.** Hacía falta la decisión humana #4,
> que se expuso al dueño del producto ese mismo día y **se respondió: opción B** (abajo).

Lo que se pidió (histórico): re-correr `script/gate_a/run.rb` y `script/gate_a/overlay.py` sobre
las 98 páginas y actualizar
[gate_a_medicion_topologia.md](gate_a_medicion_topologia.md) **en el sitio** (no crear un archivo
nuevo). **Misma muestra de 11 páginas** — 3, 17, 22, 39, 44, 56, 61, 67, 76, 91, 97 — porque su
verdad-terreno humana ya está escrita y así el antes/después es comparable. Revisar con visión
**todas** las aristas que emita el derivador, no una muestra.

⚠️ **revisado en I-20/I-21, y verificado en I-26.** El punto de partida no eran 23 aristas en 22
páginas sino **19 en 18** (3, 11, 12, 14, 22, 25, 39, 44, 52, 63, 64, 76, 77, 78, 91, 93, 94, 95 —
la 3 con dos), y **la hipótesis "19/19 correctas" se confirmó midiendo**, no asumiendo: las 19 se
revisaron con visión otra vez, después del cambio. §2 y §3.1 del informe están reescritas y el
embudo trae los dos motivos de rechazo nuevos (`raster_rival` 4, `rotated_label` 1).

**Umbral, sin cambios: ≥85 % de aristas correctas y 0 incorrectas.** → **Cumplido: 100 % y 0.**

Superarlo **no** autorizó la Fase 4 por sí solo: hacía falta la **decisión humana #4** de abajo,
porque superar el umbral no responde si T1 solo justifica el coste. **Respondida el 2026-08-01:
opción B.**

### Decisión humana #4 — ¿se re-ingesta el documento con T1 solo, o se espera a T2?

> ✅ **RESPONDIDA POR EL DUEÑO DEL PRODUCTO EL 2026-08-01: OPCIÓN B — se espera a T2.**
> La Fase 4 se implementa y se mergea **con el flag apagado**; luego 5, luego Gate B, y **sólo
> entonces** la Fase 7. **La Fase 7 no se ejecuta con las aristas de T1 solas.** La respuesta
> canónica, con su redacción completa, está en "Decisiones humanas pendientes" #4 — si alguna vez
> hay duda, manda esa lista, no esta nota.
>
> Los números medidos con los que se hizo la pregunta (I-26, informe del Gate A-bis):
>
> | | |
> |---|---|
> | Precisión de T1 | **100 %** — 19/19 aristas correctas, 0 incorrectas, todas revisadas con visión |
> | Recall de T1 | **4,6 %** — 7 de las 153 relaciones que un técnico lee en 11 páginas |
> | Cobertura | 19 aristas en **18 de 98** páginas · **~15 pares distintos** · **7 de 18 secciones sin ninguna arista** |
> | Límites conocidos | 3 de 19 omiten dispositivos intermedios de la serie (I-29) · 1 de 19 se emite por un `bbox` inflado (I-27) |
>
> Es decir: **el gate confirmó que T1 no miente, no que T1 alcance.** Lo que estaba en duda era la
> fiabilidad y ya no lo está; lo que no cambió —y no va a cambiar tocando T1— es que son 19
> aristas en 18 páginas de 98.

> **Qué significa "decisión humana" en este plan.** Es una pregunta que **ningún modelo puede
> resolver leyendo el código ni corriendo una medición**, porque la respuesta depende de dinero,
> de riesgo aceptable y de calendario de piloto — no de un hecho técnico. El modelo que llega
> aquí **se detiene, expone las opciones con sus números, y espera respuesta del dueño del
> producto**. No la resuelve por su cuenta ni la interpreta como un trámite. Las otras tres están
> listadas en "Decisiones humanas pendientes"; ésta es la cuarta y es la única que bloquea el
> tramo siguiente.

**Quién decide:** el dueño del producto (no el modelo, no el revisor de código).
**Cuándo:** justo después del Gate A-bis, con su número de precisión en la mano.
**Qué hay que responder, literalmente:** *¿se autoriza ejecutar la Fase 7 (shadow ingest, único
paso irreversible del plan) con las aristas de T1 solas, o se espera a tener también T2?*

**El dato que obliga a preguntarlo.** El Gate A-bis dio **100 % de precisión** — y aun así T1
aporta **19 aristas en 18 páginas de 98**, con un recall del **4,6 %** frente a lo que un técnico
lee en la página. Ese "aunque" del plan ya no es hipotético: se midió, y no cambia la pregunta.
Y el riesgo #1 de la tabla de riesgos —que añadir texto de topología **diluya el
embedding y baje** el recall, que es el mecanismo plausible del 62/88 → 57/88 ya medido en el
re-ingest anterior— se paga **entero** por esas 19 aristas, porque el coste del riesgo no depende
de cuántas aristas añadas sino de que toques los cuerpos de los chunks.

| Opción | Qué implica | A favor | En contra |
|---|---|---|---|
| **A · Seguir con T1 solo** | 4 → 6 → 7 (shadow ingest) → 8 → 9, como está escrito | El conocimiento de topología llega antes; la Fase 7 es A/B y su rollback cuesta un `delete` del prefijo nuevo | Se paga el riesgo de dilución del embedding entero por 19 aristas; si el recall baja, se ha gastado el paso irreversible para nada |
| **B · Esperar a T2 (recomendada)** | 4 se **implementa y mergea con el flag apagado** (es inerte por diseño: no existe ningún `TOPOLOGY_EDGE` en el índice), luego 5, Gate B, y **sólo entonces** 7 | La Fase 7 se ejecuta una vez, con las aristas de los dos tiers; el riesgo de dilución se paga una vez y con contrapartida real | El conocimiento de topología tarda más en llegar a producción |
| **C · Parar T1 aquí** | No mergear la Fase 4; ir directo a la Fase 5 y rediseñar el contrato para T2 | Evita mantener un motor que cubre el **18 %** de las páginas | Tira el trabajo de las Fases 2/3 y deja a T2 sin el ancla determinista y sin política de conflicto |

**Recomendación de este informe: opción B.** No es "parar el plan": es **desacoplar mergear la
Fase 4 de ejecutar la Fase 7**. La Fase 4 con el flag apagado no cambia ni un byte de producción
—eso es un invariante suyo, con test— así que mergearla no consume el riesgo. Lo que consume el
riesgo es la Fase 7, y ésa es la que espera.

**El Gate A-bis mantiene esa recomendación**, y lo dice con el número nuevo en la mano: la
precisión del 100 % elimina el argumento *en contra* de B (ya no hay que temer que T1 meta citas
falsas), pero no crea ninguno *a favor* de A — el riesgo de dilución del embedding sigue
pagándose entero por 19 aristas, y eso no depende de que sean correctas.

**Cómo se registra la respuesta:** quien decida lo escribe **aquí mismo, de su puño**, en la tabla
de estado de fases (fila `4`, columna Estado) y en "Decisiones humanas pendientes" #4. Hasta que
esté escrita, la Fase 7 no se ejecuta.

⚠️ **Para el modelo que ejecute la Fase 4:** comprueba que la respuesta esté **escrita en este
documento** antes de empezar. "El usuario aprobó X" contado por otra sesión, o inferido de que el
gate pasó, **no es la respuesta** — es exactamente el fallo que I-23 registró para el Protocolo de
traspaso, aplicado a una decisión humana.

---

### Fase 4 — Contrato v8: destino común de T1 y T2 · Sonnet — ✅ **CERRADA**

⛔ **BLOQUEADA — pero ya no por el gate** *(histórico)*. El Gate A falló (4 aristas incorrectas de
23), se cerraron I-13 e I-14 (Fases 2b y 3b) y **el Gate A-bis se superó** (19/19 correctas, 0
incorrectas; I-26), y la **decisión humana #4 está respondida: opción B** (2026-08-01,
"Decisiones humanas pendientes" #4). **Eso desbloquea esta fase, y sólo esta fase.** La opción B
dice literalmente: la Fase 4 se implementa y se **mergea con el flag apagado** —no cambia ni un
byte de producción, y ése es su invariante con test— y **la Fase 7 no se ejecuta** hasta tener T2
y el Gate B cerrado. No la reinterpretes.

**Cerrada en `9f9d611` (I-31, I-32).** Implementada y mergeada **con el flag
`INGESTION_LAYOUT_DIGEST_ENABLED` apagado** — invariante con test (`bin/rails test` 2123 runs / 0
failures, 471 files / 0 offenses en rubocop). Dos decisiones de implementación que el plan no
cerraba del todo, ambas registradas en I-31: **(a)** `section_path` se implementa de **un solo
nivel** — `[section_identity]` — porque la forma de dos niveles `[MARCA, MODELO]` de I-17 exige
emparejar el título de cada página de contenido contra una viñeta de su divisor, un algoritmo que
esta fase no tiene en su lista de archivos ni en su Definición de terminado; el invariante
`section_identity == section_path.first` se sostiene igual y no hay nada que romper cuando alguien
diseñe el segundo nivel. **(b)** el hilo de `topology_edges` (Rails renderizando el
`TOPOLOGY_EDGE` en el cuerpo del chunk) sólo llega hasta el final en la ruta **síncrona**
(`SingleFileChunkingService` → `ChunkMergerService` → `BatchResultsParserService`, el caso
`pdf_mixed`); en la ruta **asíncrona** (`ManualBatchIngestionService` → Anthropic Batch API →
`IngestManualBatchResultsJob`) sólo se hila el `layout_digest` de contexto — las aristas
derivadas no cruzan ese límite porque `page.cleanup` ya corrió para cuando el resultado del batch
se parsea, y esta fase no añade una capa de persistencia para salvar ese hueco.

⚠️ **revisado en I-37 — el hueco está cerrado y su justificación era falsa.** Sí había dónde
persistirlas: `web_manual_batches` es una fila durable cuyo `jsonb page_customs` ya cruza ese mismo
límite (`IngestManualBatchResultsJob#context_from_record` reconstruye todo el contexto desde ahí).
La Fase 5 añadió `page_topology_edges` a esa fila y ahora **los dos tiers** llegan al cuerpo del
chunk por la ruta asíncrona. Importa porque la ruta síncrona que esta fase hiló **no es alcanzable
desde el piloto** (`CustomChunkingPipeline` manda todo PDF de >2 páginas al Batch y levanta
`PerimeterError` con el resto): mientras el hueco estuvo abierto, ningún `TOPOLOGY_EDGE` podía
aparecer en producción, ni de T1 ni de T2.

⚠️ **revisado en I-17.** `section_path` **no tiene tres niveles**. Las páginas divisoras imprimen
**marca + lista plana de modelos**, y los dos "niveles" del ejemplo del plan (`CONTROL LEVEL 1B`,
`ALTIUS`) son **hermanos**, no padre e hijo. La forma correcta es `section_path = [MARCA, MODELO]`,
donde `MODELO` sale de emparejar el título de la página con una viñeta de su divisor. El
invariante `section_identity == section_path.first` se conserva intacto (sigue siendo la marca).
Las 18 divisoras extraídas y contrastadas contra el Apéndice E están en el informe del Gate A.

⚠️ **revisado en I-31.** Lo de arriba describe la forma conceptual correcta, pero **no es lo que
se implementó**: la Fase 4 emite `section_path` de **un solo nivel** (`[section_identity]`) porque
el emparejador título-de-página↔viñeta-de-divisor que produciría `MODELO` no estaba en el alcance
de esta fase. El invariante `section_identity == section_path.first` se sostiene igual con un solo
nivel. Quien necesite `MODELO` tiene que diseñar e implementar ese emparejador aparte; no hay
migración que hacer cuando llegue, `section_path` ya es una lista de longitud variable.

⚠️ **revisado en el Gate A.** El presupuesto de aristas por página que hay que asumir es **~0,2**,
no 12: el máximo medido en cualquier página del documento es **2** (página 3). El tope de 12
aristas/chunk y su desborde a chunk hermano **no se activan** aquí; escríbelos igual, pero no
esperes delta de conteo de chunks por ese camino.

- **Nuevo** `app/services/ingestion_layout_flag.rb` — `INGESTION_LAYOUT_DIGEST_ENABLED`.
- `batch_chunking_prompt.rb`: `INGESTION_CONTRACT_VERSION → "field_records_v8"`;
  `page_user_content` acepta `layout_digest:`; párrafo de reglas nuevo (el modelo **no** emite
  aristas; el digest es contexto de sólo lectura y no se reformula).
- `batch_results_parser_service.rb`: `TOPOLOGY_EDGE` en `FIELD_RECORD_TYPES` (:32-37); sección de
  topología **escrita por Rails**; `section_path` y `topology_edge_count` en `sidecar_metadata`
  (:495).
- `chunk_merger_service.rb`: arrastrar `section_path`.
- `rag/field_record_parser.rb`: 2 labels opcionales nuevos (`DERIVATION`, `DERIVATION_EVIDENCE`)
  en `OPTIONAL_LABELS`, `LABEL_TO_ATTRIBUTE`, los miembros de `Record` y `content_fingerprint`.
- `single_file_chunking_service.rb` / `manual_batch_ingestion_service.rb`: pasar el digest.

**Decisión clave: las aristas de T1 NO son salida del modelo.** Se derivan en Rails y se
renderizan en Rails, junto a `append_field_records` (:399-406). El modelo recibe el digest en
contenido de **usuario**, sólo lectura. `validate_field_record!` (:307-351) **rechaza** un
`TOPOLOGY_EDGE` con `method: leader_line` emitido por el modelo. Ése es el airlock que hace
verdadera la afirmación de procedencia de la Fase 6. (T2 sí emite `method: vision`, y por eso su
procedencia es distinta y más débil.)

*Definición de terminado:*
- [x] End-to-end sobre PDFs de página única con geometría doblada (`PdfLayoutExtractor`/
      `TopologyEdgeDeriver` estables), flag encendido, doble de S3 — la ruta `pdf_mixed` completa,
      de `SingleFileChunkingService` a `BatchResultsParserService`, con el digest llegando al
      modelo y la arista renderizada en el cuerpo del chunk
- [x] **Invariante**: `section_identity == section_path.first`, con test
- [x] **Invariante**: los aliases de chunk siguen recibiendo **exactamente una** etiqueta de
      sección prepuesta (sin cambios: `with_section_identity` no se tocó)
- [x] **Airlock**: un `field_record` del modelo con `k: "TOPOLOGY_EDGE"` **levanta `ParseError`**
      incondicionalmente, con test — el esquema corto del modelo (`k,h,a,r,ev,x,sw,ra,u`) no tiene
      campo `method`/`derivation`, así que la sola presencia del tipo es la señal de forjado
- [x] `DERIVATION` fuera del enum degrada a `DATA_NOT_AVAILABLE` vía `allowlisted_value`, con test
- [x] `RECORD_ID` idempotente: la misma geometría re-deriva el mismo ID, con test
- [x] Tope de 12 aristas/chunk con desborde a chunk hermano, con test del conteo (fixture
      sintético de 15 aristas; en datos reales no se activa — máximo medido 2/página, I-26)
- [x] Con el flag apagado, los cuerpos y sidecars son **byte-idénticos** a v7, con test
- [x] Suite + rubocop verdes (2123 runs / 0 failures; 471 files, 0 offenses)

### Fase 5 — Motor T2: visión sobre páginas triadas · Opus — ✅ **CERRADA**

Lo que da la capacidad **general**, para documentos donde no hay vectores que trazar.

**Cerrada en `2b3ff19` + `396b334` (I-34, I-35, I-36, I-37).** Mergeada con
`INGESTION_VISION_TIER_ENABLED` **apagado** (`bin/rails test` 2180 runs / 0 failures, 479 files / 0
offenses). **`libvips` de `Dockerfile:19` sí trae el loader de poppler** — no hay línea de apt
(I-34). **Verificado en vivo** sobre las páginas 3/17/63 con autorización explícita del dueño del
producto: la página 17, donde T1 emite `[]`, devuelve **20 relaciones** a **$0,0796**; coste medido
**$0,0675-0,0796/página**, ~**$5,40** por las 80 páginas T2 del documento. **Ese precio es de API
directa y no baja**: la llamada de visión sale por `ClaudeChunkingClient` (Messages API en streaming)
porque tiene que resolverse **antes** de enviar el batch, mientras el binario de la página existe. Por
la ruta asíncrona el 50 % de descuento del Batch API se lo llevan las llamadas de *chunking*, no las
de visión. Correr T2 por su propio batch costaría ~$2,70 y es trabajo nuevo que esta fase **no** hizo
(ver I-38).

**Rutas: las dos, y ésa fue una corrección, no el plan original.** La fase decidió primero la ruta
**síncrona** (I-34) — y esa decisión era inservible, porque `SingleFileChunkingService` **no es
alcanzable desde el piloto**: `CustomChunkingPipeline#upload_and_chunk_one` manda todo PDF de más de
`SYNC_PAGES = 2` páginas al Batch API y levanta `PerimeterError` con cualquier otra cosa. La fase
cerró entonces el hueco asíncrono que I-31 había dejado sin dueño con una justificación falsa
("no hay dónde persistirlas"): `web_manual_batches` ya cruzaba ese límite con su `jsonb
page_customs`, así que ahora lleva también `page_topology_edges` y **los dos tiers** llegan al
cuerpo del chunk por la ruta que producción usa de verdad. Ver **I-37**.

⚠️ **revisado en el Gate A, y en I-20.** Dimensionado real: **T2 tiene que correr en las 80
páginas** (79 de contenido relacional + la portada, que no tiene capa de texto). En **61 de ellas
es el único motor posible** (57 antes de que 3b vaciara las cuatro páginas de aristas falsas); en
18 T1 aporta un ancla y nada más. El motivo dominante del silencio de T1 —42,5 % de
los rechazos, dominante en 32 páginas— es que **la numeración de bornes del conector está dentro
del ráster de la regleta, no en la capa de texto** (contraejemplo canónico: la página 17 tiene ~15
relaciones con número de borne explícito y T1 emite `[]`). Eso es exactamente lo que T2 sí puede
leer, y es la mayor palanca de cobertura del plan entero.

- **Nuevo** `app/services/pdf_page_rasterizer.rb` con `Vips::Image.pdfload_buffer` (libvips ya es
  dependencia vía `image_processing`/`ruby-vips`). **Verificar primero** que el libvips de
  `Dockerfile:19` traiga el loader de poppler (`VipsForeignLoadPdfBuffer`); si no, una línea de
  apt y registrarlo como hallazgo. Reutilizar `ImageCompressionService` para acotar bytes.
- **Crops de componentes.** Con los bboxes de la Fase 2, recortar cada imagen pequeña y enviarla
  junto a su etiqueta adyacente. Eso resuelve el reconocimiento de componentes pequeños que son
  parte de un subconjunto.
- **Nuevo prompt de extracción de relaciones**, reutilizando la forma `from`/`to`/`evidence` que
  **ya existe** en
  [field_photo_prompt.rb:55-61](../../app/prompts/field_photo_prompt.rb#L55-L61)
  (`documented_connections`). **No se inventa schema.**
- Emite los **mismos** registros v8 con `method: vision`.
- Respeta `docs/RAG_SEGURIDADES_BENCHMARK.md:109-115`: enriquecimiento **en ingesta**, nunca
  visión en runtime.
- Flag: `INGESTION_VISION_TIER_ENABLED`.

⚠️ **revisado en I-31, resuelto en I-37.** "Los mismos registros v8" sólo llegan al chunk si esta
fase corre por la misma ruta que ya hila `topology_edges` (la síncrona,
`SingleFileChunkingService` → `ChunkMergerService` → `BatchResultsParserService`) o si tú misma
resuelves el hilado para la ruta asíncrona (`ManualBatchIngestionService`), que hoy no lo hace.
**Resuelto para las dos.** La síncrona ya lo hacía; la asíncrona lo hace ahora vía
`page_topology_edges` en la fila `web_manual_batches`, calculado en `submit!` mientras los binarios
de página siguen en disco. Hubo que hacerlo, no fue una mejora opcional: la ruta síncrona **no es
alcanzable desde el piloto web**, así que sin esto ningún `TOPOLOGY_EDGE` podía llegar a producción
por ninguna vía. La justificación de I-31 para dejarlo abierto ("no hay dónde persistirlas") era
falsa — ver **I-37**.

*Definición de terminado:*
- [x] Rasterizador con test sobre el fixture; DPI justificado, no mágico — `PdfPageRasterizer`,
      `PAGE_DPI = 150` (la resolución a la que se leyó la verdad-terreno humana del Gate A/A-bis)
      y `CROP_DPI = 200` (p50 198,7 / p90 202,6 de densidad nativa de colocación de las 1 646
      imágenes pequeñas del documento), con test de la conversión de coordenadas y del degradado
      de DPI
- [x] Crops anclados a su etiqueta adyacente, con test — `TopologyEdgeDeriver.label_for_image`,
      la regla anti-ráster de la Fase 3b leída **hacia adelante** en vez de reimplementada al lado
      (I-20). Medido: 1 345 de 1 646 imágenes pequeñas resuelven etiqueta (81,7 %), p50 15
      crops/página
- [x] Prompt de relaciones emitiendo v8 `method: vision`, con test de parseo — `from`/`to`/
      `evidence` reusados de `FieldPhotoPrompt`, sin schema nuevo
- [x] Test de que sin capa de texto ni vectores el tier igual produce salida
- [x] Coste por página **medido**, no estimado — $0,0675-0,0796/página en vivo sobre 3 páginas
      (~5 400 tokens de entrada, ~1 700 de salida); el informe del Gate B lo hereda medido
- [x] **Añadido, no estaba en esta lista:** el tier llega al cuerpo del chunk por la ruta que
      producción usa de verdad — la asíncrona —, con test de nivel de job de que una arista
      persistida se renderiza tras el viaje por el Batch API (I-37). Sin esto los otros seis puntos
      estaban verdes y el tier no podía dispararse nunca
- [x] Suite + rubocop verdes (2180 runs / 0 failures; 479 files / 0 offenses)

### ⛔ Gate B — T1 calibra T2 · Opus — **EJECUTADO (2026-08-02): NO SUPERADO en relaciones, SUPERADO en identidad de componente**

> ✅ **Informe entregado: [gate_b_calibracion_vision.md](gate_b_calibracion_vision.md). Cerrado por
> I-39 … I-43, commit al pie de la Tabla de estado de fases.** Lo que sigue de esta sección es el
> encargo original y se conserva porque define lo que se midió; **los números ganadores son los del
> informe**, no los de aquí.
>
> **Veredicto en una tabla:**
>
> | | Medido | Umbral | |
> |---|---|---|---|
> | Precisión de relaciones (102 juzgadas una a una) | 88,2 %, LI 95 % = **81,6 %** | > 85 % | ❌ |
> | — láminas de regleta frontal (tipo pág. 17) | 100 % (20/20), LI 86,1 % | | ✅ |
> | — láminas de regleta densa con etiquetas apiladas (tipo pág. 63/78) | 81,5 % (53/65), LI 71,8 % | | ❌ |
> | Identidad de componente | 100 % (38/38), LI **92,4 %** | | ✅ |
>
> **Degradación aplicada, no sólo escrita:** nuevo flag
> `INGESTION_VISION_TIER_RELATIONS_ENABLED`, **apagado por defecto** e independiente del flag del
> tier. T2 sigue leyendo la página y aportando `documented_components`; **no emite ni una arista**.
> Todo `TOPOLOGY_EDGE` viene de T1. Es el límite conocido del producto que esta misma sección había
> previsto como aceptable (§9.4 del informe).
>
> **Gasto real $2,2216 de $15.** El gate no se agotó por presupuesto: la cuenta de Anthropic se
> quedó **sin saldo** durante la última iteración de prompt (I-42), que quedó escrita y **sin
> medir**.

⚠️ **Umbral fijado por el dueño del producto (2026-08-01). Antes no existía: el plan decía "itera
el prompt hasta alcanzar umbral" sin decir cuál, y un gate sin número no es un gate.**

⚠️ **añadido en I-46 — el dueño preguntó de dónde salía el 85 % y la respuesta honesta es que de
ninguna derivación.** Fue un número razonable puesto a ojo. Medido el gate, esto es lo que se puede
decir con datos, y **la conclusión no es bajarlo**:

- **85 % es "1 de cada 7 relaciones mal".** Para un dato que el sistema **afirma** a un técnico, eso
  ya es alto, no bajo. Bajarlo a 80 % dejaría pasar v1 (LI 81,6 %) — pero el modo de fallo medido es
  el borne vecino, o sea el error que el técnico cablea. No es un fallo que se note; es un fallo que
  se ejecuta.
- **El número correcto no depende de la estadística sino de qué hace el sistema con la relación.**
  Tres regímenes distintos, y el umbral debería ser distinto en cada uno:
  1. **La relación se cita como instrucción** ("el borne 71 va a CERROJOS EXTERIORES") → hace falta
     más del 95 %. 85 % ya era generoso.
  2. **La relación se cita con calificador obligatorio** ("lectura de visión, verifíquela en la
     lámina") → 85 % es razonable, porque el coste del error deja de ser cablear mal y pasa a ser
     mirar la lámina. **Esto no existe hoy**: habría que construirlo en la Fase 6.
  3. **La relación no se cita nunca y sólo sirve para recuperar el chunk correcto** → la precisión
     casi no importa; incluso al 70 % ayuda al recall y no puede inducir a error.
- **Y hay una palanca mejor que mover el número: filtrar por tipo de lámina.** Los tipos A y B juntos
  dan **37 de 37, LI 92,2 %** — superan cualquier umbral razonable. El problema está localizado en el
  tipo C. Si se pudiera distinguir A/B de C automáticamente se publicarían las buenas y se callarían
  las malas, sin tocar el umbral. Hoy no se puede (I-45: la regleta es una foto), y **eso es
  exactamente lo que la Fase 5b intenta cambiar**.
  - ⚠️ **revisado en I-47.** La Fase 5b se midió y no lo cambia. Y de paso **erosiona este bullet**:
    con teselas, A+B pasa de 37/37 (LI 92,2 %) a **78/82 = 95,12 %, LI 87,98 %** — sigue por encima
    del 85 %, pero ya no es "37 de 37". Los dos tipos que se creían inmunes fallan cuando el modelo
    emite volumen. La palanca de filtrar por tipo sigue siendo la mejor de las que quedan, pero
    **sigue sin implementación posible** y su margen es menor de lo que este bullet sugería.

**Recomendación, si algún día se replantea:** no muevas el 85 %; mueve el régimen. Un umbral más bajo
sólo es defendible junto con el calificador obligatorio del régimen 2 o con el uso sólo-recuperación
del régimen 3. Cambiar el número sin cambiar el uso es cambiar la vara para que el resultado pase.

**Umbral: precisión de T2 > 85 %, afirmada con 95 % de confianza** — la misma barra que el Gate A
puso para T1, pero exigiendo que el tamaño de muestra la sostenga. Traducido a cuántas relaciones
hay que **juzgar una a una contra la lámina** (límite inferior de Clopper-Pearson al 95 %):

| Errores encontrados | Relaciones juzgadas necesarias | Precisión observada |
|---|---|---|
| 0 | **19** | 100 % |
| 1 | **30** | 96,7 % |
| 2 | **40** | 95,0 % |
| 3 | **50** | 94,0 % |
| 5 | **68** | 92,6 % |

Reglas de muestreo, porque el número solo se puede falsear:

- **Reparte a propósito entre los dos tipos de lámina medidos**, no cojas las 40 más fáciles de
  conseguir: regleta frontal con cables cortos (tipo pág. 17, T2 se lee casi perfecta) **y** conector
  doble con cables largos que cruzan la lámina (tipo pág. 63, donde I-36 encontró un mismo borne
  saliendo a dos dispositivos con dos colores de cable). Una muestra sin láminas tipo 63 da un
  número optimista y no mide lo que falla.
- **Publica el desglose por tipo de lámina además del agregado.** La decisión de degradar T2 a
  campos no-relacionales puede ser correcta para un tipo y equivocada para el otro.
- Lo que juzgues sobre las páginas **sin** verdad-terreno es **cobertura**, no precisión. No lo
  mezcles en el mismo porcentaje.
- Coste: ~$3-4 de llamadas para 40-50 relaciones juzgables. **El límite de este gate es el juicio
  humano, no el presupuesto** — las relaciones se revisan una a una con visión contra la página
  renderizada, igual que hizo el Gate A-bis con las 19 aristas de T1.
  - ⚠️ **medido (I-39): $2,2216 para 102 relaciones juzgables**, incluida una iteración de prompt.
    La estimación iba corta en relaciones y larga en dinero: una pasada sobre las 23 páginas del
    conjunto de medición cuesta $1,49 y produce ~193 relaciones. El límite acabó siendo un tercero
    que nadie previó: **el saldo de la cuenta de Anthropic** (I-42).

⚠️ **revisado en el Gate A, sin cambios tras el Gate A-bis.** La premisa "80 páginas donde ambos
tiers aplican" es falsa y la corrección de I-09 (22 páginas) todavía se queda corta en el sentido
que importa: **la verdad-terreno gratis de T1 son 19 aristas correctas en 18 páginas, y de ellas
sólo ~15 son pares distintos** (las págs. 44/76/77/78 repiten `LIMITADOR↔C300` en láminas casi
idénticas). Eso **no da significancia estadística** para medir precisión y recall de T2. Que el
Gate A-bis diera 100 % de precisión **no agranda este conjunto ni un par** (I-26). El Gate B tiene
que apoyarse además en verdad-terreno **humana**, y ya existe el primer trozo: **153 relaciones
leídas a mano con visión en 11 páginas de 10 secciones**, en el informe del Gate A. Empieza por
ahí, no por T1.

En las páginas donde ambos tiers aplican, comparar aristas T1 (deterministas) contra T2
(visión) y escribir `docs/rag/gate_b_calibracion_vision.md` con:

- **precisión y recall de T2 contra T1** — verdad-terreno gratis, sin trabajo humano;
- **qué ve T2 que T1 no puede ver** (relaciones en foto ráster, identidad de componentes
  pequeños, agrupaciones semánticas). Aquí se responde empíricamente si Opus habría captado
  relaciones que Sonnet aplanó — la pregunta que originó el Defecto 2;
- coste real por página de T2 y coste total proyectado del documento.

⚠️ **revisado en I-34, I-35 e I-36.** Cuatro cosas que este gate ya no tiene que descubrir, y dos
que hereda como trabajo nuevo:

⚠️ **añadido en I-37, corregido en I-38.** Y una quinta: T2 corre **por la ruta asíncrona**
(`ManualBatchIngestionService`), que es la única que producción usa — pero **la llamada de visión en sí
NO va por el Batch API**. Sale por `ClaudeChunkingClient` (Messages API en streaming) desde
`SubmitManualBatchJob`, porque tiene que resolverse antes del envío del batch, mientras el binario de la
página existe. Así que **T2 cuesta API directa siempre, ~$0,0796/página, con ruta asíncrona o sin ella**;
el 50 % de descuento del Batch se lo llevan las llamadas de chunking. Y la corrida tarda del orden de
40-50 minutos en enviarse porque esas llamadas van en serie. Medir llamando a
`VisionTopologyExtractor.derive` desde tu propio script no cambia el precio unitario — sólo te deja
controlar el paralelismo.

**Ya hecho, no lo repitas.** (a) La **política de conflicto ya está implementada** de forma
provisional en `VisionTopologyExtractor#drop_traced`: T2 descarta el par que T1 ya probó, en
cualquier orden y sin distinguir mayúsculas. Este gate la **confirma o la cambia**, no la escribe
desde cero. (b) El **coste por página está medido**: $0,0675-0,0796 en API directa (~5 400 tokens
de entrada, ~1 700 de salida por página), ~$5,40 por las 80 páginas T2 del documento. **T2 siempre
paga API directa**, tenga la ingestión detrás la ruta de Batch o no (I-38): el descuento del Batch API
cubre el chunking, no la visión. Lo que falta es el coste **total** de la corrida que hagas aquí. (c) `VisionTopologyExtractor`
loguea una línea `vision_topology_page` por página con tokens, DPI, bytes, número de crops, embudo
de rechazos y **huella del prompt** — el embudo del Gate A, para T2. (d) **T2 no ve las aristas de
T1**, por diseño y con test: `traced_edges` sólo sirve para deduplicar. Si algún día se le pasan al
prompt, esta medición deja de medir a T2 y empieza a medir a un copista.

**Trabajo nuevo que este gate hereda.** (e) T2 compone extremos que **no están impresos
literalmente**: en la página 63 emitió `J10-3`, `J12-7`, `J23-1` — el conector y el número de borne
existen impresos por separado, la cadena unida no. Es más útil para un técnico y a la vez es un
token que no existe en el documento, así que decide **explícitamente** si se normaliza (extremo =
número de borne, conector en `evidence`), se acepta como convención documentada, o se prohíbe en el
prompt. Ver I-36. (f) La misma página 63 emitió `J10-3` conectado a **dos** dispositivos distintos
con colores de cable distintos en la evidencia (amarillo y rojo): al menos uno es falso, y es el
primer indicio medido de que la precisión de T2 **no es uniforme** — la página 17 (regleta frontal,
cables cortos) se lee bien; la 63 (dos conectores, cables largos que cruzan la lámina) no. Mide por
tipo de lámina, no en agregado.

**Salidas obligatorias:**
- el prompt de T2 se itera hasta alcanzar umbral contra T1;
- política de conflicto fijada: **T1 gana siempre**; T2 aporta sólo lo que T1 no cubre;
- si T2 no alcanza precisión suficiente, **se limita a campos no-relacionales** (identidad de
  componente, calidad de imagen) y las relaciones quedan sólo en T1. Esa degradación es
  aceptable y se documenta como límite conocido del producto.

### 🔬 Fase 5b — Teselas de zoom: el único ataque al fallo que hundió el Gate B · Opus — **MEDIDA · HIPÓTESIS REFUTADA · flag apagado**

> ⚠️ **cerrada en I-47 (2026-08-02). La hipótesis está refutada, con esas palabras.**
>
> | | §2 del informe (v1, sin teselas) | **5b (v3 + teselas)** | Umbral |
> |---|---|---|---|
> | Agregado | 90/102 · 88,2 % · LI **81,6 %** | **246/278 · 88,49 % · LI 84,14 %** | > 85 % ❌ |
> | Tipo A (pág. 17) | 20/20 · 100 % | **19/20 · 95,00 %** | debía **no moverse** — bajó |
> | Tipo B (97/91/77/22) | 17/17 · 100 % | **59/62 · 95,16 %** | debía **no moverse** — bajó |
> | Tipo C, **mismas 10 páginas del §2** | 53/65 · 81,5 % · LI 71,8 % | **81/100 · 81,00 % · LI 71,93 %** | debía subir hacia 95 % — **no se movió** |
> | Coste | $0,065/página | **$0,1633/página · $3,7559** | previsto ~$0,14 / ~$3,30 |
>
> Las 278 relaciones se juzgaron una a una con la regla del §1.2 sin cambiarla, contra la lámina
> renderizada, ampliando a 300-600 dpi cada fila de bornes dudosa. Desglose completo y detalle por
> página en el **§2-bis** del [informe](gate_b_calibracion_vision.md).
>
> **Consecuencia, la que esta misma sección dejó escrita:** *"el veredicto del Gate B es
> definitivo: el límite no es de resolución sino de la capacidad del modelo para seguir un
> conductor, y la degradación a campos no-relacionales pasa de ser provisional a ser permanente."*
> `INGESTION_VISION_TIER_ZOOM_TILES` **no se enciende**.
>
> Dos cosas que la medición añade y que esta sección no preveía: el experimento **está
> confundido** (corrió con `vision_topology_v3`, no con v1, así que cambiaron tres variables a la
> vez — no debilita un veredicto negativo pero impide la lectura contraria), y de paso **cierra el
> paso 3 del plan**: v3 queda medido, no hacen falta los ~$1,50 de su medición separada.

Nace del §10 del [informe del Gate B](gate_b_calibracion_vision.md) y de I-40. **No es una fase de
construcción: es un experimento con una predicción falsable**, y el código ya está escrito.

**La hipótesis, en una línea.** Los 9 errores de "celda vecina" que hundieron el gate ocurren donde
la fila de bornes ocupa 40-60 px de la página renderizada a 150 dpi, y **todos se resolvieron sin
ambigüedad al ampliar a 300 dpi durante el juicio humano**. La ampliación que el juez necesitó es la
que el modelo nunca tuvo.

**Por qué no hay detector, que es un hallazgo en sí (I-44).** Lo primero que se intentó fue localizar
la regleta por geometría y recortarla. No se puede: los nombres de las celdas (`SE5 SE6 SE7`,
`109 111 112`, `B1…B6`) **no están en la capa de texto ni en los `rects`** — son píxeles dentro de la
foto de la regleta. Medido: la página 78 tiene 35 palabras y **ninguna** es un nombre de celda; sus
`rects` son marcos de recorte de página, no celdas. Es la misma causa que I-15 le encontró a T1,
vista desde el otro lado. Así que no se detecta nada: **se parte la página en teselas y se mandan
todas**, y el que localiza es el modelo.

**Qué se implementó** (commit al pie de la tabla de fases):

- `PdfPageRasterizer#tiles` — 3×2 teselas con 10 % de solape a `ZOOM_DPI = 300`. En este documento
  (960×540 pt) son 6 imágenes de ~1500×1271 px. El solape existe para que una regleta que cae en un
  corte siga entera en alguna tesela.
- `VisionTopologyPrompt` las envía tras la página completa, etiquetadas `ZOOM n of 6`, diciendo
  explícitamente que **no añaden contenido**, sólo resolución para distinguir una celda de su vecina.
- Flag propio `INGESTION_VISION_TIER_ZOOM_TILES`, **apagado**. No cambia nada hasta que alguien lo
  encienda.
- **Corregido de paso, I-44:** el tope `MAX_LONG_EDGE_PX` se aplicaba al render de página completa
  también cuando lo que se emitía era un recorte, así que en este documento **todos los recortes de
  componente se venían rasterizando a 150 dpi y `CROP_DPI = 200` no significaba nada** desde la
  Fase 5. Ahora cada recorte tiene su propio techo. Sube la resolución de los recortes de componente
  sin que nadie lo pidiera: es parte de lo que hay que volver a medir.

**Verificación hecha sin gastar API:** se volcó a disco la tesela 4 de la página 78 y se leyó con
visión. `SFH SNH SE5 SE6 SE7 SE8 SE9` salen perfectamente legibles y se ve que el verde sale de
`SE5`, el amarillo de `SE6` y el rojo de `SE7` — exactamente los dos datos que T2 falló dos veces en
esa página. El experimento está bien planteado; lo que falta es puntuarlo.

**Predicción falsable, escrita antes de medir.** Si la hipótesis es cierta:

- el tipo C (regleta densa) sube de **81,5 %** hacia el 95 %;
- el tipo A y el tipo B **no se mueven** (ya están al 100 %);
- la precisión agregada supera el 85 % con el límite inferior por encima del umbral;
- el coste por página sube de $0,065 a ~**$0,14**.

Si el tipo C **no** se mueve, la hipótesis está refutada y el veredicto del Gate B es definitivo: el
límite no es de resolución sino de la capacidad del modelo para seguir un conductor, y la degradación
a campos no-relacionales pasa de ser provisional a ser permanente. **Ese resultado negativo también
vale lo que cuesta**, porque cierra la pregunta.

*Definición de terminado:*
- [x] Corrida sobre las **mismas 23 páginas** del conjunto de medición, con `GATE_B_ZOOM_TILES=true`
      — `tmp/gate_b_5b.json`
- [x] Las **278** relaciones juzgadas con la **misma regla** del §1.2 del informe, contra la
      lámina renderizada, no contra la salida anterior — fueron 278, no 102: con teselas el modelo
      emite un 44 % más
- [x] Desglose por tipo de lámina publicado, comparado lado a lado con el §2 del informe — §2-bis
- [x] Coste real anotado ($3,7559), y el flag **no** se enciende: LI 84,14 % < 85 %
- [x] Entrada **I-47** en el Registro con el veredicto — negativo, y I-48 con el confundido

### Fase 6 — Contrato de generación · Opus (6a) / Sonnet (6b)

Se envía **antes** del re-ingest porque es demostrablemente inerte: no existe ningún
`TOPOLOGY_EDGE` en el índice todavía. Se observa delta cero y eso valida el despliegue.

> ⚠️ **revisado en I-24.** Eso vale para **6b**, no para 6a. 6a **sí** cambia respuestas hoy: al
> anclar el soporte de un par a una línea `ACTION:`, degrada también el par correcto que la
> evidencia documenta sólo en prosa o en una fila de tabla (medido). Es fail-closed y es lo que
> pide la instrucción, pero el delta esperado de 6a **no es cero**.

**6a — Endurecimiento primero** (`rag/answer_safety_processor.rb`): rechazar cualquier línea con
`->`/`conect…` cuyo par de extremos no sea un par de substrings de alguna línea `ACTION:` de la
evidencia. Bloquea el encadenado obvio (`A→X` + `B→X` ⇒ `A→B`), que hoy **pasa** para nombres
tipo `CONECTOR`. **No se extiende `IDENTIFIER_PATTERN`**: es sitio congelado en
`test/architecture/no_hardcoded_equipment_test.rb`, y una comprobación agnóstica del corpus es
lo correcto. Es un **endurecimiento**, así que puede y debe ir antes que 6b.

**Cerrada en `1ecd41c`.** Los extremos se leen de la propia línea: la etiqueta en mayúsculas más
cercana a cada lado de una flecha o de un verbo `conect…`/`cablead…`/`wired` (`conector`/
`conectores` son sustantivos y no cuentan como relación). El chequeo es **aditivo**: la ruta de
identificadores conserva su contrato exacto en toda línea cuyos extremos sabe leer, y la nueva
sólo corre donde aquélla no emite veredicto. `IDENTIFIER_PATTERN` quedó intacto. Alcance y
contrapartidas medidas en **I-24** y **I-25**.

**6b — Relajación con procedencia**, reemplazando
[generation.txt:35-39](../../app/prompts/bedrock/generation.txt#L35-L39):

⚠️ **revisado en I-29 e I-30.** El párrafo dado abajo en la versión original de esta fase no
incluía la frase "A TOPOLOGY_EDGE pair is not a claim that those are the only two components
on that run" — la añadió I-30 para cerrar I-29 (Gate A-bis): 3 de las 19 aristas medidas (16 %)
son una "serie con intermedio omitido" (el conductor atraviesa un dispositivo que el par
`from`/`to` no nombra), y sin esa frase el párrafo "verbatim" original habría autorizado citar
el par como si fuera el circuito completo. El resto del párrafo **sí** se cerró verbatim como
estaba escrito aquí.

```
- A physical connection claim ("component → connector/terminal") is supported only
  when the same evidence fragment explicitly names both endpoints as a pair. Seeing
  both labels on a page, nearby labels, or a diagram title is not enough. YOUR OWN
  reading of a line's position is never evidence.
  The one exception is a RECORD_TYPE: TOPOLOGY_EDGE record: its endpoint pair was
  traced from the drawing before indexing, so you may report it. Reproduce its ACTION
  pair verbatim and state it comes from the diagram's traced connection line. A
  TOPOLOGY_EDGE pair is not a claim that those are the only two components on that
  run — never present it as the complete circuit or the whole series. When the
  record's DERIVATION is vision, add that it was read from the image and must be
  confirmed against the complete diagram. Never merge two TOPOLOGY_EDGE records into a
  chain, never invert one, and never create one for a pair no TOPOLOGY_EDGE record
  names — for those, say the diagram shows the wiring and it must be confirmed against
  the complete diagram.
```

Tres propiedades: la lectura de posición **por el modelo** sigue prohibida; el encadenado queda
vetado; y la licencia está anclada a un tipo de registro que **sólo la ingesta escribe**, con la
procedencia `leader_line` vs `vision` visible en la respuesta.

**Cerrada en `82093a8` (I-30).** El párrafo de arriba reemplazó
[generation.txt:35-39](../../app/prompts/bedrock/generation.txt#L35-L39) tal cual, con el añadido de
I-29 ya incorporado. En `rag/answer_safety_processor.rb`, el guardia de pares trazados
(`traced_pair?`, extendido de 6a) ahora lee cada bloque `FIELD_RECORD`/`END_FIELD_RECORD` por
separado (antes leía todas las líneas `ACTION:` sueltas del texto) para poder emparejar cada
`ACTION` con **su propia** `DERIVATION`. Cuando esa `DERIVATION` es `vision`, el par sólo se
considera soportado si la propia línea de la respuesta trae un calificador de imagen
(`imagen|image|foto|photo`) **y** un calificador de confirmación contra el diagrama
(`confirm…|verific…` cerca de `diagrama|esquema|diagram|schematic`) — ambos en la misma línea. Un
par `leader_line` no lo necesita: el chequeo de 6a ya lo cubre sin cambios. No se tocó
`FieldRecordParser` (su contrato `KNOWN_LABELS` es de la Fase 4/contrato v8, todavía bloqueada) ni
`IDENTIFIER_PATTERN`; el parseo de bloque es una regexp local al mismo estilo agnóstico del corpus
que ya usa 6a.

*Definición de terminado — controles negativos (Minitest offline, sin Bedrock):*
- [x] `test/prompts/bedrock_generation_prompt_test.rb`: la inferencia por posición sigue
      prohibida; `$output_format_instructions$` sigue **último**; el párrafo nuevo aparece
      **exactamente una vez** (compactación de prompt, `AGENTS.md:163-165`)
- [x] `answer_safety_processor_test.rb`: `"LIMITADOR -> CONECTOR AI"` **sobrevive** cuando la
      evidencia contiene el bloque `TOPOLOGY_EDGE` — *cubierto por 6a (`1ecd41c`)*
- [x] Mismo archivo: **se rechaza** cuando la evidencia sólo tiene las dos etiquetas en líneas
      separadas. *Éste es el control real* — *cubierto por 6a*
- [x] Mismo archivo: encadenar `A -> B` desde `A -> X` + `B -> X` se rechaza — *cubierto por 6a,
      con arista y con prosa; y la inversión también (⚠️ revisado en I-25)*
- [x] Mismo archivo: una arista `DERIVATION: vision` llega a la respuesta **con** su calificador
      de verificación en campo; sin él, se rechaza — *cubierto por I-30*
- [x] `seguridades_rubric_calibration_test.rb`: los **52 casos pasan sin cambios** (⚠️ revisado
      en I-24: son 52 desde la rúbrica v4.1, no 42), y el renderizado de topología matchea
      **cero** patrones `penalized` de las 6 rúbricas (5 baterías + holdout congelado) — *cubierto
      por I-30*
- [x] Suite + rubocop verdes — 2101 runs / 0 failures, 469 files / 0 offenses

### Fase 7 — Shadow ingest A/B · ✅ AUTORIZADA — **el runbook paso a paso está en el Apéndice G**

> ✅ **DESBLOQUEADA el 2026-08-02.** El dueño respondió la decisión humana #6: **opción (a)**, se
> ejecuta con visión encendida y relaciones apagadas. Queda derogada la prohibición de la decisión
> #4 en este punto y sólo en éste — su premisa era que T2 aportaría relaciones, y la Fase 5b (I-47)
> la mató. Presupuesto: **~$5,18** (sin teselas; `INGESTION_VISION_TIER_ZOOM_TILES` se queda
> apagado, así que los ~$13,06 de esa variante no aplican).
>
> **No ejecutes esta fase desde esta sección.** Lo que sigue es el diseño y los porqués; la
> **secuencia ejecutable —qué prompt va a qué modelo, en qué orden, y qué corres tú en la
> terminal— está en el Apéndice G bajo "Fase 7 — RUNBOOK"**. Esta sección estaba escrita como un
> párrafo con el go/no-go mezclado con la escritura del script y era inejecutable.
>
> **Ya no es "el único paso irreversible":** el dueño habilitó el versionado del bucket el
> 2026-08-02 (verificado, `Status: Enabled`). Un borrado accidental es recuperable — restaurando
> versiones **y** resincronizando el data source, que cuesta trabajo manual y downtime. La regla
> "este script nunca borra" se mantiene, pero por coste de recuperación, no por pérdida definitiva.
> Detalle en el bloque "Reversibilidad" del runbook.

⚠️ **revisado en I-39, I-41 e I-43.** El Gate B degradó T2 a campos no-relacionales
([informe](gate_b_calibracion_vision.md)): con los flags por defecto, **el shadow ingest escribe
las 19 aristas de T1 y ninguna de visión**, más la identidad de componente. Eso es exactamente lo
que se autorizó, sabiéndolo.

⚠️ **revisado en I-49 — "más la identidad de componente" es falso.** La revisión del script (PASO 2)
siguió el código y `VisionTopologyExtractor::Result#components` **no lo consume nadie en la ruta de
ingesta**: `ManualBatchIngestionService#topology_for_page` (`:194-198`) usa `vision.edges` y tira
`vision.components`; el único lector de `.components` en todo el repo es `script/gate_b/run.rb:93`.
Con las relaciones apagadas `drop_relations` devuelve `[]`
(`vision_topology_extractor.rb:323-326`), así que **el shadow ingest escribe T1 y nada más**, y la
llamada de visión se paga entera sin indexar un solo registro. Las tres consecuencias de abajo
siguen valiendo salvo la primera, que **pierde su sujeto**: el A/B no compara identidad de
componente, porque la identidad de componente no llega al chunk. Hilarla es código de la Fase 5, no
de la 7 — registrado como hallazgo, no arreglado aquí.

Tres consecuencias concretas, ya asumidas en la autorización:

1. **Lo que se mide cambia de sujeto.** El A/B ya no compara "con y sin relaciones de visión", sino
   "con y sin **identidad de componente** de visión" más las 19 aristas de T1. Presupuesta la
   visión igualmente: T2 se sigue llamando y se sigue pagando (~$5,18 por las 80 páginas, coste
   medido en el informe §6 — API directa siempre, I-38), sólo que su salida relacional se descarta.
   Si eso no compensa, la alternativa honesta es correr la Fase 7 con `INGESTION_VISION_TIER_ENABLED`
   apagado del todo y ahorrarse la llamada.
2. **El `RECORD_ID` no idempotente de I-35 deja de morder, y se sabe por qué.** Sin aristas de
   visión no hay `evidence` de modelo en ninguna huella. Si alguien reactiva las relaciones, I-43
   acotó el problema: las relaciones **directas** de T2 sí fueron reproducibles byte a byte entre
   dos corridas; las que varían son las **relaciones en serie**, donde el modelo elige qué
   dispositivo del recorrido nombra como extremo lejano.
3. **`drop_traced` casi no se dispara (I-41).** Si se reactivan las relaciones, hace falta antes
   normalizar el extremo (`X114 1` → `X114`): T2 nombra el pin donde T1 nombra el conector, así que
   de las 19 aristas de T1 la deduplicación sólo habría bloqueado 2, y el chunk recibiría el mismo
   hecho dos veces con dos redacciones.

**No se re-ejecuta `script/reingest_seguridades_2026-07-25.rb`.** Hace `delete_prefix` en un
bucket **con versionado ya habilitado (2026-08-02, verificado: `Status: Enabled`)** y su corrida
previa bajó la precisión 62/88 → 57/88 — daño que el versionado **no** deshace, porque no estuvo en
el borrado sino en el re-troceo; está documentado
como "no repetir" en `docs/RAG_SEGURIDADES_STATUS.md`.

- **Nuevo** `script/shadow_ingest_v8.rb`:
  - **nunca borra**; escribe en `bulk_chunks/<account>/<uid_nuevo>/` bajo un **segundo
    `KbDocument`**. Los 97 chunks actuales siguen indexados y consultables;
  - parametrizado por ENV (hoy `ACCOUNT_ID = 1` es literal en los scripts existentes);
  - gate de confirmación explícito, al estilo `RAG_INGEST_CONFIRM=1`;
  - **ingesta por `manual_batch_v1`**, no `web_v1`: las claves codifican la página
    (`chunk_p<N>_<M>.txt`) y se retira gratis el índice de páginas que
    `SectionNeighborExpander` se construye a mano (:86-131).
- Secuencia: **6 páginas primero** → diff de cuerpos revisado con visión contra el PDF (**Opus**)
  → go/no-go → sólo entonces las 98.
- Puntuar ambos documentos con las mismas rúbricas vía `RAG_SEGURIDADES_DOCUMENT_KEY`.
- Los documentos deprecados se purgan del KB en **un paso propio y medido**, no aquí.

⚠️ **revisado en I-31.** La Fase 4, tal como se implementó, **sólo renderiza `TOPOLOGY_EDGE` en la
ruta síncrona** (`SingleFileChunkingService` → `ChunkMergerService` → `BatchResultsParserService`,
el caso `pdf_mixed`). `ManualBatchIngestionService` — el servicio existente detrás del
`ingestion_path: "manual_batch_v1"` que este bullet pide reutilizar — sólo hila el `layout_digest`
de contexto hacia el modelo; las aristas derivadas **no** cruzan el límite asíncrono del Batch API
(no hay dónde guardarlas entre el envío y `IngestManualBatchResultsJob`, que parsea mucho después
y sin el binario de la página). Si `script/shadow_ingest_v8.rb` construye su ingesta llamando a
`ManualBatchIngestionService` tal cual, **el shadow ingest de SEGURIDADES no va a llevar ninguna
arista de topología**, con el flag encendido o no — el "delta de conteo de chunks" del punto
siguiente saldría en cero por esa razón, no porque no haya aristas que indexar. Antes de escribir
el script, decidir explícitamente una de dos: (a) diseñar `shadow_ingest_v8.rb` para llamar
`PdfLayoutExtractor`/`TopologyEdgeDeriver` por página y pasar `topology_edges:` directo a
`BatchResultsParserService`, igual que hace hoy la ruta síncrona (sin pasar por
`ManualBatchIngestionService`); o (b) construir la capa de persistencia que I-31 dejó sin dueño
para que las aristas sobrevivan el viaje por el Batch API. Cualquiera de las dos es trabajo nuevo,
no hilado existente — regístralo como alcance de esta fase, no lo des por hecho.

⚠️ **revisado en I-34, I-35 e I-37.** Tres consecuencias de que la Fase 5 exista, y la primera
**borra trabajo** de esta fase:

**La opción (b) ya está hecha: no es alcance tuyo.** El párrafo de arriba te manda decidir entre (a)
conducir los derivadores desde el script o (b) construir la capa de persistencia. La Fase 5
construyó (b) — `page_topology_edges` en la fila `web_manual_batches`, escrito en `submit!` mientras
los binarios de página aún existen, leído por `IngestManualBatchResultsJob` — porque sin ella la
ruta síncrona que I-34 había elegido resulta **no ser alcanzable desde el piloto** y ningún
`TOPOLOGY_EDGE` podía llegar a producción (I-37). Así que `script/shadow_ingest_v8.rb` **puede
reutilizar `ManualBatchIngestionService` tal cual**, como decía el bullet original, y las aristas de
los dos tiers llegarán al chunk. Lo que **sí** sigue en pie es verificarlo leyendo el cuerpo
escrito, no asumirlo por el flag.

**Cuidado con el precio: la visión NO se abarata por ir dentro de la ruta de Batch (I-38).** La
llamada de T2 sale por `ClaudeChunkingClient` (Messages API) desde `SubmitManualBatchJob`, antes del
envío del batch, así que paga **API directa**: ~**$5,40** por las 80 páginas T2 del documento, no
~$2,70. El 50 % de descuento del Batch cubre el chunking. Presupuéstalo y déjalo en el informe; no es un
coste que la Fase 4 tuviera. Cuenta también el tiempo: esas llamadas van **en serie**, del orden de
40-50 minutos para 98 páginas (I-37 (e)); si molesta, la mitigación ya escrita es el patrón
`chunk_pages_parallel` que existe en la ruta síncrona. Y si quieres el precio de Batch para la visión,
eso es un batch propio para T2 — trabajo nuevo, ver I-38.

**El `RECORD_ID` de una arista `vision` NO es idempotente (I-35).** La Fase 4 hizo idempotente el
`RECORD_ID` sobre geometría metiendo `derivation`/`derivation_evidence` en la huella — y eso funciona
para T1 porque su `evidence` es una cadena determinista. La `evidence` de T2 es prosa de un modelo:
la misma página re-ingestada produce otra redacción y por tanto **otro `RECORD_ID`**. Consecuencias
concretas para esta fase: la corrida de 6 páginas y la de 98 **no** comparten IDs de registro de
topología para las aristas de visión; un re-run del shadow ingest no es un no-op; y el "delta de
conteo de chunks" hay que leerlo por conteo, no por identidad de registros.

*Definición de terminado:*
- [x] El script no contiene ninguna llamada de borrado sobre el prefijo de producción — **verificado
      en el PASO 2 (I-49)**, incluida la ruta indirecta `BatchResultsParserService:390`, que sí se
      dispara con `manual_batch_v1` y queda neutralizada por la fachada `WriteOnlyS3`
- [ ] Corrida de 6 páginas, diff de cuerpos revisado y adjuntado al informe
- [ ] Delta de conteo de chunks explicado antes de las 98 (el desborde de topología crea chunks
      nuevos; hoy son 97 = 1 por página) **y las aristas de topología llegan de verdad al chunk
      escrito** — verificarlo leyendo el cuerpo, no asumirlo por el flag encendido (I-31).
      ⚠️ **I-49:** el conteo predicho es un **suelo**, no una igualdad — asume 1 chunk de modelo por
      página. Superarlo no es un descuadre; quedarse por debajo sí pide explicación
- [ ] Las 42 rúbricas corridas sobre **ambos** documentos, resultados lado a lado
- [ ] `script/rag_seguridades_recall_probe.rb`: **rank por caso antes/después**, no sólo
      pass/fail
- [ ] Rollback probado: borrar el prefijo shadow y su `KbDocument` deja producción intacta

### Fase 8 — Eval ampliado · Sonnet

- Congelar los 42 casos actuales como gate de no-regresión.
- **Nuevo** `script/fixtures/rag_seguridades_topology_v1.json`: los `required` son **cadenas de
  etiqueta verbatim emitidas por el digest de la Fase 2**, no regex ajustadas a mano. Una cadena
  impresa citada del PDF no se puede "tunear". Ojo con los verbatim reales: el PDF imprime
  `STOP FOSO` y `BOTO. REVISION`, no "STOP FONDO" ni "BOTÓN REVISIÓN" (ver Apéndice D).

⚠️ **revisado en el Gate A.** El informe del Gate A **es la verdad-terreno de esta fase y ya está
escrito**, aunque el gate no se superara: trae los 18 divisores extraídos y contrastados, los 98
títulos de página, **272 filas de tabla LED bien formadas en 72 páginas**, la verdad-terreno visual
completa de la página 3 (que **corrige el Apéndice D**, ver I-18) y una tabla de 14 verbatims
impresos con la paráfrasis que **no** matchea. Úsala; no reconstruyas nada de eso. Dos trampas
adicionales medidas allí: `PdfLayoutExtractor` devuelve `CARLOSSILVA` donde la página imprime
`CARLOS SILVA` (I-13), y la extracción de tablas LED mete filas espurias en 40 de las 72 páginas,
así que los `required` de tabla hay que tomarlos de las 32 páginas limpias o filtrarlos por columna.
⚠️ **revisado en I-35 e I-36.** El bullet de arriba —"los `required` son cadenas de etiqueta
verbatim emitidas por el digest"— vale para T1 y **no** para T2. Tres cosas que no se pueden
convertir en `required` sin más: (a) la `evidence` de una arista `vision` es **prosa de un modelo, no
determinista**, así que un `required` que la cite literalmente falla en la siguiente corrida (I-35);
usa los **extremos**, que sí son transcripción; (b) desde I-34 esa prosa se pide en el idioma de la
página (`locale:`), así que tampoco es estable frente a un cambio de locale; (c) los extremos de T2
**no siempre están impresos verbatim**: puede emitir `J10-3` donde la página imprime `J10` y `3` por
separado (I-36). Si el Gate B decide normalizarlo, los `required` de topología de visión hay que
escribirlos **después** de esa decisión, no antes. Sigue en pie lo de I-30: una respuesta que cite
una arista `vision` necesita el calificador de imagen o el guardia la degrada.

⚠️ **revisado en I-39 e I-40 — el párrafo de arriba queda en suspenso, no resuelto.** El Gate B
apagó las relaciones de visión, así que **hoy no existe ninguna arista `vision` que citar** y los
tres problemas (a), (b) y (c) no tienen sujeto. Dos cosas que sí son alcance de esta fase ahora:

- **Hay un campo nuevo que evaluar y no es una arista.** T2 aporta `documented_components`
  (identidad de componente) con precisión medida 38/38, LI 92,4 % — la única salida de visión que
  superó el gate. Si el eval no la mira, la Fase 8 mide un sistema al que le falta la mitad que sí
  funciona. Los `required` de esos casos son la **etiqueta impresa** (`SOBRECARGA`, `TEMPERATURA
  MAQUINA`), que sí es transcripción verbatim, nunca el `canonical_component`, que es prosa de
  modelo con el mismo problema (a) de siempre.
- **Los extremos compuestos se aceptaron como convención (I-39), no se normalizaron.** Si algún día
  vuelven las relaciones, un `required` puede ser `J10-3` aunque **ese token no exista en el PDF**:
  la página imprime `J10` y `3` por separado. Un control negativo que lo busque en el texto plano no
  lo encontrará, y eso es correcto, no un fallo del eval.

- Cubrir las **18 marcas** del Apéndice E, no 10 preguntas: eso es lo que hace que el muestreo
  aleatorio deje de sorprender.
- Reutilizar `script/rag_seguridades_recall_probe.rb` tal cual para el rank por caso.
- Cada patrón relajado necesita su control negativo pareado, congelado como test
  (`docs/RAG_SEGURIDADES_BENCHMARK.md:76-79`).

*Definición de terminado:*
- [ ] Batería nueva con cobertura de las 18 secciones
- [ ] Los 42 casos previos intactos, sin editar aserciones
- [ ] Cada `required` nuevo trazable a una cadena verbatim del digest
- [ ] `seguridades_rubric_calibration_test.rb` extendido, suite verde

### Fase 9 — Promoción · Haiku

Gate verde en ambas baterías ⇒ re-apuntar el pin al documento v8. Rollback: re-apuntar.

*Definición de terminado:* pin re-apuntado, gate verde adjunto, `docs/RAG_SEGURIDADES_STATUS.md`
actualizado con la nueva identidad de producción.

### Fase 10 — Foto-consulta: sólo diseño, sin código · Sonnet

Hoy `QueryOrchestratorService` (:109-170) corta en `@images.any?` antes de cualquier
clasificación o retrieval y devuelve un diagnóstico; `BedrockClient#query` (:55-58) hace
literalmente `opts.delete(:images)`. Escribir `docs/rag/foto_consulta_diseno.md`:
`FieldPhotoAnalysisService` → etiquetas visibles y familia de placa → query de retrieval →
`Rag::StructuredEvidenceRoute.build` reutilizado verbatim, detrás de flag, **sin crear nunca un
`KbDocument`**. Nota de sinergia: el motor T2 de la Fase 5 y esta ruta comparten el problema de
reconocimiento visual, así que el prompt de T2 es el punto de reutilización natural. Incluir
coste del turno extra y superficie de abstención nueva. **Sin código.**

---

## Decisiones de diseño fijadas

### Dónde vive una arista: en el **cuerpo** del chunk, más dos escalares en el sidecar

Los `metadataAttributes` son filtrables, **no embebidos**. Una arista ahí no se recupera con
"¿a qué conector va el LIMITADOR?", no puede ser un fragmento citado y es invisible para
`AnswerSafetyProcessor#evidence_text` (:239-247) — quedaría inerte igual que el backfill de
`section_identity`. Tampoco en `aliases`: `CHUNK_ALIAS_LIMIT = 8` y el slot 1 ya es
`section_identity`.

### Forma exacta: se reutiliza la gramática `FIELD_RECORD` existente, no se inventa bloque

```
FIELD_RECORD:
RECORD_ID: FR-<sha16>
SOURCE_SECTION_OR_PAGE: CONTROL LEVEL 1B – HIDRAULICO - PREMONTADA
RECORD_TYPE: TOPOLOGY_EDGE
ACTION: LIMITADOR -> CONECTOR AI
EXPECTED_RESULT: DATA_NOT_AVAILABLE
DERIVATION: leader_line
DERIVATION_EVIDENCE: polilínea (332.2,153.3)->(332.2,248.1)->(252.4,154.7) termina en el corchete rotulado CONECTOR AI (x 305-385, y 242-248)
EVIDENCE: LIMITADOR | CONECTOR AI
END_FIELD_RECORD
```

Cada elección es portante:
- **`ACTION: A -> B`** hace que la línea matchee `CONNECTION_CLAIM_PATTERN` (:36-37) y nombre
  ambos extremos en un mismo fragmento — lo que exige `reject_unsupported_connection_claims`
  (:144-152). Es byte-idéntico a lo que ya renderiza la ruta de foto
  ([field_photo_results_parser.rb:62](../../app/services/field_photo_results_parser.rb#L62)). Cero
  gramática nueva del lado de respuesta.
- **`RECORD_TYPE`** no se valida contra lista en `FieldRecordParser#build_record` ⇒ sin cambio de
  parser por el tipo.
- **`DERIVATION`** es enum cerrado (`leader_line` | `vision`) por `allowlisted_value` (:465-468):
  un valor suministrado por el LLM degrada a `DATA_NOT_AVAILABLE` en vez de forjar procedencia.
  Es también lo que permite a la respuesta calificar distinto una arista trazada de una leída
  por visión.
- **`EXPECTED_RESULT: DATA_NOT_AVAILABLE`** — label obligatorio; una arista no tiene resultado
  esperado.
- **`EVIDENCE`** no puede ir vacío (`unverifiable_non_stop_field_record?` :231-242 descarta
  registros con `ev` en `DATA_NOT_AVAILABLE`). Ambos extremos son texto real del PDF, así que la
  cita es literalmente cierta.
- **`RECORD_ID`** por el `field_record_id` existente (:447-463) con los campos de derivación
  añadidos ⇒ geometría idéntica re-deriva ID idéntico y el re-ingest es idempotente.

**Presupuesto y consecuencia en número de chunks.** Objetivo ~150-700 palabras, nunca >1000. Una
arista renderizada ≈35 palabras; las ~12 de la página 3 ≈420 sobre ~300 de narrativa. **Tope 12
aristas/chunk con desborde a un chunk hermano.** SEGURIDADES es hoy exactamente 1 chunk por
página (97 chunks = páginas 2-98), así que un chunk de desborde es un chunk *nuevo*: **eso es un
delta de conteo y debe aparecer en el diff del re-ingest**, no descubrirse después.

**Sidecar: exactamente dos claves nuevas.** `topology_edge_count` (entero, filtrable, y le da al
gate un número que comparar sin descargar cuerpos) y `section_path` (lista; `aliases` ya prueba
que Bedrock acepta listas). **`section_identity` se queda con su significado exacto actual,
definido como `section_path.first`**, así que `DocumentOverviewBuilder`,
`SectionNeighborExpander` y `FamilyAmbiguityDetector` no ven ningún cambio. Esa derivación es la
garantía de retrocompatibilidad y es un invariante testeable. El subtítulo de página **no** entra
en `section_path`: sigue siendo el heading `## ` del cuerpo, que `Rag::BoardHeading.label` ya lee.

---

## Riesgos y rollback

| Riesgo | Mecanismo | Mitigación |
|---|---|---|
| **La topología diluye el embedding y BAJA el recall** — la repetición más probable de la historia | 12-15 aristas × 35 palabras sobre 300 de narrativa halvan la densidad léxica del texto que responde; la página rankea *peor* para preguntas de LED/tabla. Es plausiblemente el mecanismo del 62/88 → 57/88, cuando v4→v5 también añadió texto | Tope 12 + desborde. **Medir rank por caso antes/después** en los 42, no sólo pass/fail (Fase 7) |
| **Escalar a Opus dispara el coste** | Un gate de complejidad mal calibrado manda ~todas las páginas a Opus 4.8: coste *y* comportamiento de extracción distinto | Fase 1 exige proyección de coste antes de activar; tope explícito de fracción; escalada por orden de complejidad |
| El digest cambia lo que el modelo escribe del contenido no-topológico | Entrada nueva re-tira la narrativa de cada página, o sea los 42 casos que hoy pasan | Digest sólo en contenido de usuario; instrucción explícita de no reformularlo; diff de 6 páginas antes de las 98 |
| **Una arista errónea es peor que ninguna** | Encadenado mal resuelto en T1, o alucinación en T2 | T1: extremo dentro de bbox de etiqueta impresa, ≤4 segmentos, una etiqueta por extremo, ambiguo ⇒ nada. T2: calibrado contra T1 en Gate B y degradado a campos no-relacionales si no alcanza umbral. Fixture de cadena mala que debe dar cero |
| **T2 se convierte en canal de alucinación** | Visión inventa una relación que no está dibujada | `DERIVATION: vision` es procedencia más débil y **visible en la respuesta**; T1 gana en conflicto; control negativo que exige el calificador |
| `section_path` se filtra a los aliases | Reproduce la fuga de ALTIUS ya documentada | `with_section_identity` sigue prepongiendo exactamente una etiqueta; test de invariante |
| **Sincronizar el backfill de `section_identity` cambia DOS comportamientos a la vez** | `SectionNeighborExpander#authorize` (:150-165) tiene un acantilado en :156 (`return nil if divider_identity.present?`): al sincronizar, el mecanismo interino de página adyacente se **apaga** para todos los divisores; y `DocumentOverviewBuilder` empieza a responder overview de forma determinista | **Paso propio y medido, nunca plegado al re-ingest.** Con el shadow ingest v8 los sidecars nuevos llevan `section_path` nativo, así que el backfill sobre los 97 viejos queda superado y puede no necesitar sync |
| El bump de contrato invalida la deduplicación | `ContentDedupService` tratará todos los assets v7 como MISS | Correcto e inerte: un bump no dispara re-parseo por sí solo. Registrar si se observa lo contrario |

**Irreversible: sólo el re-ingest.** Convertido en A/B por la Fase 7, su rollback cuesta un
`delete` del prefijo **nuevo**.

**Rollback por fase:** 0 → `git revert`. 1-5 → nada cambia en producción (flags apagados, ningún
artefacto escrito). 6 → `git revert` de un archivo; inerte hasta que exista una arista. 7 →
borrar prefijo shadow + `KbDocument` shadow. 9 → re-apuntar el pin.

---

## Decisiones humanas pendientes (antes de la Fase 7)

> **Qué es una "decisión humana" aquí.** Una pregunta que ningún modelo puede cerrar leyendo el
> código ni corriendo una medición, porque depende de dinero, de riesgo aceptable o de calendario
> de piloto. El modelo que llegue a una de éstas **se detiene, expone las opciones con sus
> números y espera respuesta del dueño del producto**; no la resuelve por su cuenta. La respuesta
> se escribe **aquí**, en esta lista, y en la Tabla de estado de fases.

1. **Qué cuenta es dueña del documento.** No existe account 1 localmente y el documento es
   invisible en la UI. Es decisión, no código;
   `script/backfill_seguridades_kb_document_2026-07-26.rb` la ejecuta después.
2. **Si se autoriza el sync del backfill de `section_identity`** como paso medido propio, o se
   deja morir superado por el shadow ingest v8 (opción preferida).
3. **La fracción de páginas que se autoriza escalar a Opus**, con la proyección de coste de la
   Fase 1 en mano.
4. **Si se ejecuta la Fase 7 (shadow ingest) con las aristas de T1 solas o se espera a T2.**
   Añadida tras el Gate A fallido. Bloquea la Fase 7, **no** la Fase 4 (que es inerte con el flag
   apagado). Opciones, números y recomendación —opción B, desacoplar mergear la 4 de ejecutar la
   7— en "Decisión humana #4" dentro de la Ruta de remediación. **Sin respuesta escrita aquí, la
   Fase 7 no se ejecuta.**
   Expuesta al dueño del producto el 2026-08-01 por el Gate A-bis, con sus números medidos:
   precisión de T1 100 % (19/19, 0 incorrectas), recall 4,6 %, 19 aristas en 18 de 98 páginas,
   ~15 pares distintos, 7 de 18 secciones sin ninguna arista.
   - **✅ Respuesta (dueño del producto, 2026-08-01): OPCIÓN B — se espera a T2.**
     La Fase 4 **se implementa y se mergea con el flag apagado** (es inerte por diseño), luego la
     Fase 5, luego el Gate B, y **sólo entonces** la Fase 7. **La Fase 7 no se ejecuta con las
     aristas de T1 solas.** Registrada por el Gate A-bis por instrucción directa del dueño en la
     misma sesión; el dueño ejecuta las fases siguientes en sesiones aparte.
   - **Estado de la secuencia:** Fase 4 cerrada (`9f9d611`), **Fase 5 cerrada (`2b3ff19` +
     `396b334`)**, **Gate B ejecutado (I-39 … I-43)**.
   - ⚠️ **revisado en I-39: esta decisión choca de frente con el veredicto del Gate B.** "La Fase 7
     no se ejecuta con las aristas de T1 solas" se escribió cuando se daba por hecho que T2 aportaría
     relaciones. T2 no alcanzó el umbral y sus relaciones están apagadas, así que hoy un shadow
     ingest escribiría **exactamente las aristas de T1 solas**, más la identidad de componente de
     T2. Es la decisión humana **#6**, abajo. No la resuelva quien ejecute la Fase 7.

5. **✅ Umbral y presupuesto del Gate B (dueño del producto, 2026-08-01).** El plan pedía "iterar el
   prompt hasta alcanzar umbral" sin definir ninguno. Fijados: **precisión de T2 > 85 % con 95 % de
   confianza** (tabla de tamaños de muestra en la sección del Gate B) y **$15 de presupuesto total**,
   que no se excede sin preguntar. Con el coste medido de T2 ($0,0796/página, siempre API directa —
   I-38) el presupuesto da ~7 pasadas sobre el conjunto de medición de ~25 páginas, y el umbral se
   alcanza juzgando 19-68 relaciones según cuántos errores aparezcan. El límite del gate es el juicio
   humano, no el dinero.
   - **Cerrada por I-39.** Ejecutado con $2,2216 de los $15 y 102 relaciones juzgadas una a una. La
     tabla de tamaños de muestra se quedó corta por el lado bueno: hubo 12 errores, no 0-5, así que
     hizo falta una muestra de 102. El límite acabó siendo ninguno de los dos previstos — la cuenta
     de Anthropic se quedó sin saldo (I-42).

6. **✅ RESUELTA — opción (a): SÍ se ejecuta la Fase 7 con las aristas de T1 solas.**
   **Respondida por el dueño del producto el 2026-08-02**, después de leer el veredicto de la Fase
   5b (I-47) y el desglose de qué compra y qué no compra la fase. Queda **derogada** la prohibición
   de la decisión #4 en este punto concreto y sólo en éste: la #4 la escribió alguien que suponía
   que T2 aportaría relaciones, y esa premisa está medida y muerta.
   - **Lo que se autoriza:** shadow ingest con `INGESTION_VISION_TIER_ENABLED` **encendido** (se
     paga la visión, ~$5,18 por las 80 páginas) y `INGESTION_VISION_TIER_RELATIONS_ENABLED` /
     `INGESTION_VISION_TIER_ZOOM_TILES` **apagados**. El A/B mide identidad de componente + las 19
     aristas de T1.
   - **Lo que el dueño sabe y acepta al autorizarlo:** el delta esperado en precisión de respuesta
     es **cercano a cero** (19 aristas sobre 98 páginas). Lo que compra es la capacidad nueva
     (`documented_components`) en producción y el contrato v8 validado de punta a punta, que es lo
     que desbloquea las Fases 8 y 9. **Nadie debe reportar "la Fase 7 no mejoró la precisión" como
     un hallazgo: está previsto aquí, por escrito, antes de correrla.**
   - **Lo que NO se autoriza:** volver a encender relaciones de visión, tocar el umbral del 85 %,
     re-ejecutar `script/reingest_seguridades_2026-07-25.rb`, ni borrar nada.

   Planteada por el veredicto del Gate B (I-39), 2026-08-02. Las opciones que había, con lo
   que costaba cada una ya medido:
   - **(a) Ejecutar igual.** El shadow ingest escribe las 19 aristas de T1 y la identidad de
     componente de T2 (38/38 juzgadas, LI 92,4 %). Se sigue pagando la visión: ~$5,18 por las 80
     páginas. Se gana el campo no-relacional en producción y el A/B que valida el contrato v8 de
     punta a punta.
   - **(b) Ejecutar sin visión.** `INGESTION_VISION_TIER_ENABLED` apagado: sólo T1, coste ~$0. Se
     mide el 4,6 % de cobertura relacional del Gate A-bis y nada más.
   - ~~**(c) Esperar.** Intentar antes la palanca del §10 del informe (recortar la fila de bornes a
     300 dpi y remedir), que es la única hipótesis con una predicción falsable sobre el modo de
     fallo que hundió el gate. Cuesta ~$1,50 comprobarla, más saldo en la cuenta.~~
     ⚠️ **revisado en I-47 (2026-08-02): la opción (c) ya no existe. Se hizo y salió que no.**
     La Fase 5b se midió: 278 relaciones juzgadas una a una, **88,49 %, LI 84,14 % — sigue por
     debajo del 85 %**. El tipo C no se mueve sobre las mismas páginas (81,5 % → 81,0 %) y los
     tipos A y B, que debían quedarse quietos, empeoran. Costó $3,7559, no $1,50.
     **Ya no hay ninguna hipótesis pendiente sobre el modo de fallo**, así que esperar no compra
     información: sólo retrasa. La decisión se reduce a **(a) o (b)**.

## Fuera de alcance

- Reescribir retrieval, `RagRetrievalProfile` o `generation.txt` desde cero: los comentarios de
  `RagRetrievalProfile:13-39` son dos rechazos **medidos** de los tweaks obvios; rehacerlo es
  volver a perder ambos experimentos.
- Tirar las rúbricas actuales.
- Acotar el prompt por audiencia.
- Visión en runtime (sólo en ingesta).
- Retirar `KNOWN_HARDCODED_LOCATIONS` R1/R3/R4 del test de arquitectura: post-piloto, los
  desbloquean precisamente chunks más ricos.
- Arreglar la deriva de configuración detectada de paso (registrada aquí para no perderla, **no
  se toca en este plan**): `bin/update-parsing-prompt.sh:8-9` apunta a KB/DS obsoletos
  (`VBB72VKABV`/`OWRPGSX6XK`) y sería peligroso ejecutarlo; `lib/tasks/kb.rake:457` reporta
  temperatura por defecto `0.3` cuando el real es `0.1`; `BedrockKbChunk:45,65` guarda un
  snapshot que contradice producción; `RAG_FAMILY_AMBIGUITY_GUARD_ENABLED` no está declarado en
  `config/deploy.yml`.

---

# Apéndices — referencia verificada

## Apéndice A — Comandos de inspección usados

```bash
# Texto con geometría de una página (y desde ARRIBA)
pdftotext -bbox-layout -f 3 -l 3 "<pdf>" -

# Texto plano de todo el documento (ya extraído en tmp/pdfs/seguridades.txt)
pdftotext -layout "<pdf>" -

# Suite y linter
bin/rails test                       # base: 2180 runs / 0 failures (tras la Fase 5)
bin/rails test test/services/rag     # subconjunto RAG
bin/rubocop
bin/ci                               # gate completo

# Estado real del KB en AWS
bin/rails kb:config                  # embeddings, prefijos, chunking, parsing prompt
bin/rails kb:documents               # documentos indexados + estado
bin/rails kb:status

# Auditoría de chunks / sidecars existentes
RAG_INGESTION_CHUNKS_PREFIX=bulk_chunks/1/<uid>/ bin/rails runner script/evaluate_ingestion_field_records.rb
bin/rails runner script/audit_seguridades_sidecar_manifest_2026-07-29.rb

# Benchmarks
RAG_SEGURIDADES_RUBRIC=script/fixtures/rag_seguridades_rubric.json \
  RAG_SEGURIDADES_OUTPUT=tmp/run.json bin/rails runner script/rag_seguridades_benchmark.rb
bin/rails runner script/rag_seguridades_recall_probe.rb   # rank real por pregunta, top-k 20
```

## Apéndice B — Extracción de geometría verificada (base de la Fase 2)

Este código **se ejecutó** contra la página 3 y produjo los números de este plan. Es el punto de
partida, no pseudocódigo. Nótese que hereda de `HexaPDF::Content::Processor` y que hay que
añadirle la captura de texto (`decode_text_with_positions`) en la misma pasada.

```ruby
require "hexapdf"

doc = HexaPDF::Document.open(pdf_path)
page = doc.pages[2]                       # 0-indexado ⇒ página 3

collector = Class.new(HexaPDF::Content::Processor) do
  attr_reader :ops, :segs
  def initialize(*a)
    super
    @ops = Hash.new(0); @segs = []; @cur = nil
  end
  def move_to(x, y)  = (@ops[:m] += 1; @cur = [x, y])
  def line_to(x, y)  = (@ops[:l] += 1; @segs << [@cur, [x, y]] if @cur; @cur = [x, y])
  def curve_to(*)    = @ops[:c] += 1
  def append_rectangle(x, y, w, h) = @ops[:re] += 1
end.new

page.process_contents(collector)
long = collector.segs.select { |a, b| (a[0] - b[0]).abs + (a[1] - b[1]).abs > 20 }

# Inventario de imágenes con clase de tamaño
xo = page[:Resources] && page[:Resources][:XObject]
xo&.each { |name, obj| next unless obj[:Subtype] == :Image
  puts "#{name}: #{obj[:Width]}x#{obj[:Height]}" }
```

**Resultado medido en la página 3:** `MediaBox [0,0,960,540]`; **73 segmentos largos**;
**19 XObjects imagen** — `Image35` 1920×1080 e `Image48` 1536×864 (fotos de placa) más ~15
pequeñas (`Image52` 127×94, `Image58` 105×183, `Image67` 77×175, `Image120` 63×232,
`Image118` 41×36, …). Ejemplos de cadenas en codo:

```
(332.2,153.3) -> (332.2,248.1)      # vertical, sube al corchete
(333.3,154.7) -> (252.4,154.7)      # horizontal, hacia la etiqueta
(252.4, 23.5) -> (252.4,156.3)
(405.8,153.3) -> (405.8,248.1)      # otra, también al corchete de AI
(719.2,151.6) -> (719.2,246.4)      # al corchete de AG
(750.7,151.6) -> (750.7,246.4)      # al corchete de AG
(305.4,241.9) -> (384.7,244.4)      # el corchete de CONECTOR AI
```

**Conversión de coordenadas:** `y_hexapdf = 540 − y_pdftotext`. `CONECTOR AI` está en
y=298 top-down ⇒ **y≈242 bottom-up**, que es exactamente donde terminan las verticales.

## Apéndice C — Censo del documento (98 páginas)

| Métrica | Valor |
|---|---|
| Páginas totales | 98 |
| Páginas con ≥10 segmentos largos **y** ≥3 imágenes pequeñas | **80** |
| Páginas con 0 segmentos largos (divisores) | 12 |
| Páginas sin ninguna imagen | 0 |

Muestra de las primeras 30 (página · segmentos largos · imágenes · imágenes pequeñas):

```
1:40/10/6   2:0/4/1    3:73/19/16  4:64/21/18  5:67/24/21  6:64/21/18
7:66/27/24  8:4/4/1    9:70/33/30  10:77/35/32 11:82/39/36 12:87/26/23
13:67/32/29 14:93/34/31 15:0/4/1   16:63/26/24 17:65/27/25 18:70/37/34
19:65/27/25 20:70/37/34 21:64/27/25 22:110/33/30 23:0/4/1  24:47/20/17
25:86/33/30 26:88/32/29 27:4/4/1   28:55/25/23 29:68/23/21 30:79/26/24
```

Las páginas con 0-4 segmentos y 1 imagen pequeña (2, 8, 15, 23, 27…) son los **divisores de
sección**: coinciden con el Apéndice E. Sirven de fixture del caso "array vacío".

⚠️ **revisado en el Gate A.** "12 páginas con 0 segmentos (divisores)" es correcto pero se lee
mal: **hay 18 divisores**, los del Apéndice E. Sólo 12 tienen 0 segmentos (2, 15, 23, 35, 41, 49,
51, 54, 60, 66, 87, 92); los otros 6 (8, 27, 37, 47, 70, 80) llevan un adorno vectorial de esquina
de 4-6 segmentos. Ninguno de los 18 tiene líneas guía y en los 18 el derivador devuelve `[]`
correctamente. Cifras exactas del recuento completo (9 078 segmentos, 18 156 extremos) en el
informe del Gate A §3.

## Apéndice D — Verdad-terreno de la página 3 (fixture principal de la Fase 3)

Subtítulo impreso: `CONTROL LEVEL 1B – HIDRAULICO - PREMONTADA`
Sección jerárquica (impresa en el divisor, página 2): `ALJO` / `CONTROL LEVEL 1B` / `ALTIUS`

Tabla LED impresa (y top-down):
```
y=80   LED (x=40)              SERIE (x=169)
y=99   DL2                     SERIE CERROJOS CERRADA
y=118  DL3                     SERIE PUERTAS CERRRADA      ← "CERRRADA" con tres R en el original
y=138  DL4                     SERIE SEGURIDADES CERRADA
```

Conectores: `CONECTOR AI` (x=316, y=298) · `CONECTOR AG` (x=701, y=298).
Corchetes medidos: **AI x 305-385**, **AG x 638-784**, ambos en y≈242-248 bottom-up.

**Las 12 etiquetas de componente, con su x medida y su texto VERBATIM:**

| Texto impreso (verbatim) | x |
|---|---|
| `FINAL CARRERA SUPERIOR` (+ `SOLO HIDRAULICO`) | 64-79 |
| `CERROJOS EXTERIORES` | 188-192 |
| `PUERTAS EXTERIORES` | 291-298 |
| `FINALES` | 395 |
| `STOP FOSO` | 462 |
| `POLEA TENSORA` | 476-482 |
| `LIMITADOR` | 504 |
| `AFLOJACABLES` | 572 |
| `ACUÑAMIENTO` | 574 |
| `BOTO. REVISION` | 650-657 |
| `CERROJOS EMBARQUE 1` | 797-802 |
| `CERROJOS EMBARQUE 2` | 797-802 |

⚠️ **Verbatim vs. paráfrasis.** El PDF imprime `STOP FOSO` y `BOTO. REVISION`. La lectura humana
los citó como "STOP FONDO" y "BOTÓN REVISIÓN". **La Fase 8 debe usar el verbatim**, no la
paráfrasis, o los `required` no matchearán nunca.

**Caso fixture #1 — la ambigüedad de `ACUÑAMIENTO`.** La lectura humana asignó 8 componentes a
AI y 5 a AG, con `ACUÑAMIENTO` en **ambas** listas (13 menciones, 12 etiquetas distintas). La
proximidad en x daría AI=7 / AG=5, con `ACUÑAMIENTO` (x=574) sólo en AG. **La diferencia es
exactamente `ACUÑAMIENTO`.** El derivador debe resolverlo por polilíneas, y las tres salidas
aceptables son: (a) una arista a un único conector, (b) dos aristas si hay dos líneas guía
distintas, (c) **ninguna arista** si es ambiguo. **Lo inaceptable es elegir por proximidad.**
Registrar la resolución en el informe del Gate A.

Lectura humana de referencia (a validar, no a asumir):
- AI → LIMITADOR, FINAL CARRERA SUPERIOR, CERROJOS EXTERIORES, ACUÑAMIENTO, PUERTAS EXTERIORES,
  FINALES, POLEA TENSORA, STOP FOSO
- AG → ACUÑAMIENTO, AFLOJACABLES, BOTO. REVISION, CERROJOS EMBARQUE 1, CERROJOS EMBARQUE 2

⚠️ **revisado en I-18 — la lectura humana de arriba es incorrecta y queda superada.** Validada con
visión sobre la lámina renderizada en el Gate A: `ACUÑAMIENTO` está **sólo en AG**, no en ambos.
El cable verde sale del borne 8 de AG, entra en `ACUÑAMIENTO`, sigue a `AFLOJACABLES`, sigue a
`BOTO. REVISION` y vuelve al borne 7 de AG: una serie de tres dispositivos en un lazo. Verdad-terreno
corregida, **7 en AI y 5 en AG, 12 relaciones para 12 etiquetas, ninguna repetida**:

- **AI** → `FINAL CARRERA SUPERIOR` (vía el bloque auxiliar 10/9 y el enlace punteado) ·
  `CERROJOS EXTERIORES` (gris) · `PUERTAS EXTERIORES` (rojo) · `FINALES` · `STOP FOSO` ·
  `POLEA TENSORA` (los tres en un lazo magenta en serie) · `LIMITADOR` (dos cables, marrón y azul
  marino)
- **AG** → `ACUÑAMIENTO` · `AFLOJACABLES` · `BOTO. REVISION` (lazo verde en serie) ·
  `CERROJOS EMBARQUE 1` · `CERROJOS EMBARQUE 2` (lazo violeta en serie)

Ésta es la verdad-terreno de la página 3 para la Fase 8. Detalle y capturas en
[gate_a_medicion_topologia.md](gate_a_medicion_topologia.md) §8.

## Apéndice E — Las 18 secciones y sus páginas divisoras

Tabla revisada por humano contra el PDF, ya congelada como aserción de aborto dentro de
`script/backfill_seguridades_section_identity_2026-07-29.rb` y documentada en
`docs/RAG_SEGURIDADES_METADATA_BACKFILL_FASE2_DECISION_2026-07-29.md`. **No la reconstruyas.**

| Página divisora | Sección |
|---|---|
| 2 | ALJO |
| 8 | CARLOS SILVA |
| 15 | CTA |
| 23 | EDEL |
| 27 | ELECMEGON |
| 35 | ENIER |
| 37 | EXCELSIOR |
| 41 | FAIN |
| 47 | HATS-ASOCIADOS |
| 49 | INELCA |
| 51 | KONE |
| 54 | MP |
| 60 | ORONA |
| 66 | OTIS |
| 70 | RECOBA |
| 80 | SCHINDLER |
| 87 | SISTEL |
| 92 | THYSSEN |

El inventario de series/LED por marca y modelo está en
`/Users/lahirisan/Documents/Danebo/Danebo RAG elevator  Agosto/estructura_pdf_seguridades.txt`
(18 marcas, p.ej. `EDEL-K3: 37 Puertas Hueco / 39 Puertas Cabina / 41 Cerrojos Cabina y
Exteriores`; `TWISTER TW: SSEG / SPM / SPA`). Es material de apoyo para la Fase 8.

## Apéndice F — Identidad de producción y flags

**Producción** (`docs/RAG_SEGURIDADES_STATUS.md:334-342`):
KB `Y7RZWMFJSR` · DS `PJ0N58DMHG` · bucket `multimodal-source-destination` ·
`account_id: 1` · `document_uid: b61f5d54-ff42-414a-97b7-01682d16f4b5` ·
prefijo `bulk_chunks/1/b61f5d54-…/` = **97 objetos** ·
contrato `field_records_v5`, `ingestion_path: web_v1` · SHA del PDF `1843b13d81ae…`.
**El bucket no tiene versionado.**

**Modelos:** generación/query `global.anthropic.claude-haiku-4-5-20251001-v1:0`
(`bedrock_client.rb:14`) · embeddings `amazon.titan-embed-text-v2:0`, 1024 dim ·
ingesta texto `claude-sonnet-4-6` (`MODEL_TEXT`) · ingesta multimodal `claude-opus-4-8`
(`MODEL_MULTIMODAL`), ambos vía Anthropic Messages/Batch API, no Bedrock.

**Flags existentes** (todos `ENV[...] == "true"` detrás de un módulo de un método):
`RAG_STRUCTURED_EVIDENCE_ROUTE_ENABLED` (**el único encendido en producción**),
`RAG_EVIDENCE_SELECTOR_ENABLED`, `RAG_EVIDENCE_EXPANSION_ENABLED`,
`RAG_EVIDENCE_CARDS_ENABLED`, `RAG_CITATION_ATTRIBUTION_CONTRACT_ENABLED`,
`RAG_PARTIAL_ABSTENTION_CONTRACT_ENABLED`, `RAG_FAMILY_AMBIGUITY_GUARD_ENABLED`,
`SHOW_RAG_SOURCES`, `BEDROCK_RERANKER_ENABLED` (los gates de coste **fallan** si está en
`true`), `QUERY_ROUTING_ENABLED`.

**Flags nuevos de este plan:** `INGESTION_VISUAL_TRIAGE_ENABLED` (Fase 1),
`INGESTION_LAYOUT_DIGEST_ENABLED` (Fase 4), `INGESTION_VISION_TIER_ENABLED` (Fase 5).

**Retrieval de referencia:** `RagRetrievalProfile` da top-k 3 (pinned) / 5 (safety) / 8 (open) /
10 (foto) / 15 (exhaustivo) / 20 (bloque esquemático), techo `max_top_k = 20` impuesto por
`ContractualLimits`; búsqueda `HYBRID`; reranking **apagado**; máximo 2 llamadas al modelo por
turno.

## Apéndice G — Prompts de arranque por fase

Copiar y pegar tal cual al modelo asignado. Cada uno es autosuficiente: asume que el modelo no
tiene ningún contexto previo. Sustituir `<PLAN>` por `docs/rag/plan_conocimiento_visual.md` una
vez hecho el Paso 0.

**Preámbulo común** (va al inicio de todos):

> Lee `<PLAN>` completo antes de escribir una línea de código, incluida la sección "Cómo usar
> este documento", la tabla de invariantes y el "Registro de hallazgos de implementación" al
> final: si una sección está marcada `⚠️ revisado en I-NN`, la entrada `I-NN` gana. Lee también
> `AGENTS.md`, el `AGENTS.md` con scope de cada directorio que toques, y
> `docs/rag/hallazgos_gate_piloto.md`. Trabaja **sólo** tu fase; lo que veas roto en otra se
> registra como hallazgo, no se arregla. Sin dependencias nuevas. `bin/rails test` y `bin/rubocop`
> verdes antes de entregar; base **actual** 2180 runs / 0 failures y 479 files / 0 offenses (tras la
> Fase 5, `d899d45`), y actualiza esa cifra al cerrar la tuya.
>
> **Al cerrar, aplica el "Protocolo de traspaso" completo — los 5 pasos, no sólo el commit:**
> entrada `I-NN` en el Registro; **edición en el sitio** (no sólo mención) de cada fase posterior
> que tu hallazgo invalide, en su sección **y** en su prompt de este Apéndice si tiene uno; tu fila
> en la Tabla de estado de fases con el hash real; y, **antes de entregar**, releé tu propia
> columna "Impacto en fases posteriores" y confirma que cada fase que nombraste ya tiene el
> marcador `⚠️ revisado en I-NN` escrito donde corresponde. Escribir el impacto en esa columna sin
> ir a editar la fase referida dice que hiciste el traspaso sin haberlo hecho.

---

**Fase 0a · Haiku**
> Ejecuta la Fase 0a de `<PLAN>`. `app/controllers/concerns/locale_switchable.rb:17` asigna
> `I18n.locale` global en un `before_action` sin restaurarlo; con hilos de Puma reutilizados se
> filtra fuera de la request y hace la suite dependiente del orden (síntoma: 1 de 9 corridas da
> 7 fallos en `document_overview_responder_test.rb`, que espera `"Documento:"` y recibe
> `"Document:"`). Conviértelo en `around_action` con `I18n.with_locale`. Es el único
> `I18n.locale =` sin scope del repo; el resto ya usa `I18n.with_locale` y te sirve de patrón.
> Verifica con **9 corridas consecutivas** de la suite completa. Cierra H-05 en el libro de
> hallazgos.

**Fase 0b · Sonnet**
> Ejecuta la Fase 0b de `<PLAN>`. `Rag::BoardHeading.mentioned?("EDEL-K3 …", "… EDEL-K2 …")`
> devuelve `true` porque `word_match?` acepta 4 caracteres de prefijo común y las placas hermanas
> con guion comparten seis. Desde el commit `9941f9e` eso decide "responder en vez de preguntar"
> en `app/services/rag/ambiguous_model_responder.rb:113-137`, así que con una sola hermana
> recuperada el técnico puede recibir una respuesta **sobre la placa equivocada** — es un hueco de
> seguridad (H-03). Arréglalo **sin modificar `word_match?`**: añade una capa de rechazo
> `sibling_conflict?` dentro de `mentioned?` que, cuando un token de la etiqueta y uno de la
> pregunta comparten raíz pero difieren en sufijo, exija match exacto de token. Los 36 casos de
> `test/services/rag/board_heading_test.rb` deben seguir verdes **sin editar ninguna aserción**.
> Añade el test de responder: una sola hermana recuperada + pregunta que nombra la otra ⇒ menú,
> no respuesta. Cierra H-03.

**Fase 1 · Sonnet**
> Ejecuta la Fase 1 de `<PLAN>`. Objetivo: que el clasificador Haiku que **ya corre** decida la
> escalada a visión antes de parsear, sin añadir ninguna llamada LLM. Amplía el schema JSON de
> `PageRelevanceFilter::BatchFilter` (`app/services/page_relevance_filter.rb:409-419`) con
> `visual_complexity` (`none|moderate|high`), `has_visual_relations` y `component_count` —
> clasificar, no describir, el coste está en los tokens de salida. Crea
> `app/services/document_class_profile.rb`. Corrige el gate de
> `FileMultimodalRouter#route_page:126-137`: conserva `text_chars < 100 && ratio > 0.7` como
> detector de página escaneada y **añade** un disparador de complejidad visual (polilíneas
> presentes Y ≥N imágenes pequeñas, o `visual_complexity: high`); fija N con el censo del
> Apéndice C, no a ojo. El defecto que arreglas: en el documento de prueba, con miles de chars de
> capa de texto, ese gate **nunca** se cruzó y Opus 4.8 no se activó en 98 páginas. Impón un tope
> de fracción de páginas escalables (`ContractualLimits::MANUAL[:max_opus_page_fraction]`, hoy
> `1.0`) escalando por complejidad descendente. Todo detrás de
> `INGESTION_VISUAL_TRIAGE_ENABLED`. **Entregable bloqueante**: `docs/rag/triaje_visual_medicion.md`
> con la clasificación de las 98 páginas y la proyección de coste al 0/25/50/100 % de escalada.
> Sin ese número el flag no se activa. Test de que con flag apagado el routing es byte-idéntico.

**Fase 2 · Sonnet**
> Ejecuta la Fase 2 de `<PLAN>`. Crea `app/services/pdf_layout_extractor.rb` y
> `app/services/page_layout_digest.rb`, y amplía `PageImageDensityAnalyzer#compute_image_area`
> (:64-88) para devolver también `images:` con `bbox` y `size_class` **sin cambiar las claves que
> ya devuelve** (`PageRelevanceFilter` y `FileMultimodalRouter` las consumen). Parte del código
> del **Apéndice B**, que está verificado contra el documento real: un **único**
> `HexaPDF::Content::Processor` que en **una sola pasada** capture cajas de glifos
> (`decode_text_with_positions`) y `move_to`/`line_to`/`append_rectangle`. Respeta el contrato de
> datos de `PdfLayoutExtractor.extract` tal como está escrito en el plan; la Fase 3 lo consume.
> **La trampa de esta fase es la convención de coordenadas**: todo en el sistema de HexaPDF, y
> desde abajo (`y_hexapdf = alto − y_pdftotext`); escribe un test que falle si alguien la
> invierte. Descarta segmentos con `|Δx|+|Δy| ≤ 20`. `PageLayoutDigest` devuelve `nil` sobre 400
> tokens. Nada de producción debe invocar el extractor todavía: demuéstralo con un grep.

**Fase 3 · Opus**
> Ejecuta la Fase 3 de `<PLAN>`. Crea `app/services/topology_edge_deriver.rb`, que consume el
> contrato de `PdfLayoutExtractor.extract` (Fase 2) y encadena polilíneas por extremos
> compartidos para resolver aristas etiqueta→conector. Es la pieza de mayor riesgo del plan:
> **una arista falsa citada es el peor fallo posible de un sistema de seguridad**, así que las
> guardas son el trabajo, no un detalle — el extremo terminal debe caer dentro del bbox de una
> etiqueta impresa (tolerancia explícita y justificada), cadena de ≤4 segmentos, exactamente una
> etiqueta en cada extremo, y **ambiguo ⇒ no emitir nada**. No implementes
> `method: column_proximity`: sólo `leader_line`. Fixture principal: página 3, contra la
> verdad-terreno del **Apéndice D**, que incluye las 12 etiquetas con su x medida y los corchetes
> de `CONECTOR AI` (x 305-385) y `CONECTOR AG` (x 638-784) en y≈242-248. Resuelve el **caso
> fixture #1, `ACUÑAMIENTO`**: la lectura humana lo puso en ambos conectores, la proximidad en x
> lo pone sólo en AG; las tres salidas aceptables son una arista, dos aristas si hay dos líneas
> guía, o ninguna — lo inaceptable es elegir por proximidad. Añade un fixture de cadena mala
> conocida que debe resolver a **cero**, y una página divisora que devuelva `[]`.

**Gate A · Opus**
> Ejecuta el Gate A de `<PLAN>`. Corre el extractor (Fase 2) y el derivador (Fase 3) sobre las 98
> páginas de `SEGURIDADES 1.1-1.pdf` y escribe `docs/rag/gate_a_medicion_topologia.md` con: aristas
> por página y total; páginas con 0 aristas y por qué (divisor / sin vectores / ambigüedad
> rechazada); **tasa de acierto contra lectura humana** en ≥6 páginas de secciones distintas
> incluida la 3 — **lee las páginas con visión y compara, no asumas**; el `section_path` de 3
> niveles derivado de las 12 divisoras contra el Apéndice E; filas de tabla LED con su agrupación;
> cuántas páginas quedan sin cobertura T1 (dimensiona la Fase 5); y la resolución del caso
> `ACUÑAMIENTO`. **Umbral para continuar: ≥85 % de aristas correctas y 0 incorrectas en la muestra
> revisada.** Si no se alcanza, **para y registra el hallazgo** — no autorices la Fase 4. Este
> informe es además la verdad-terreno de la Fase 8, así que no se desperdicia si se para.

**Fase 2b · Sonnet** — *el siguiente paso real del plan*
> Ejecuta la Fase 2b de `<PLAN>`, que cierra el hallazgo **I-13** y es una de las dos causas por
> las que el Gate A **no se superó**. Lee primero
> `docs/rag/gate_a_medicion_topologia.md` §4.2 completo: tiene los contraejemplos medidos.
> `PdfLayoutExtractor` (Fase 2) rompe el texto rotado 90°: devuelve un `words` **por glifo**, con
> `bbox` invertido (`x0 > x1`) o de altura cero, y el agrupamiento por `y` descendente **invierte
> el orden de lectura**. Eso produjo dos citas falsas en producción de la Fase 3: en la página 61
> el borne impreso `P35B` sale como `"P"`,`"3"`,`"5"`,`"B"` y el derivador emitió
> `CERRADURAS EXTERIORES -> B`; en la página 67 el borne `ES` se emitió como `SE`, escrito al
> revés. **La decisión ya está tomada y no la reabras: se descarta, no se rescata** — marca esas
> entradas con `rotated: true` y deja que la Fase 3b las ignore. Rescatar el orden de lectura es
> más trabajo y más riesgo, y **no compra cobertura**, porque los bornes que importan están
> rasterizados (I-15), no rotados. `rotated:` es una clave **aditiva**: no cambies la forma ni el
> orden de las entradas de `words`, que la Fase 3 y la 5 consumen tal cual. Arregla de paso el
> espacio que se pierde cuando un rótulo **cambia de tipografía a mitad** (el divisor de la
> página 8 imprime `CARLOS SILVA` y el extractor devuelve `CARLOSSILVA`); es el mismo
> `merge_into_words`. Actualiza el bloque de contrato de datos de `<PLAN>` con la clave nueva.
> **No toques `LINE_NOISE_MAX_MANHATTAN_PT`**: I-16 midió que bajarlo **empeora** la cobertura
> (23 → 21 aristas) y mata una arista correcta de la página 3.

**Fase 3b · Opus**
> Ejecuta la Fase 3b de `<PLAN>` (requiere 2b mergeada). Cierra el hallazgo **I-14**, la segunda
> causa del Gate A fallido, y es la pieza de mayor riesgo que queda: **una arista falsa citada es
> el peor fallo posible de un sistema de seguridad**. Lee `docs/rag/gate_a_medicion_topologia.md`
> §4.3 antes de escribir nada. El defecto: el comentario de `TERMINAL_TOLERANCE_PT = 25` dice, con
> razón, que lo que hace segura la holgura no es la distancia sino la **unicidad** — pero la
> unicidad se evalúa **sólo sobre texto**, y en este documento la numeración de bornes suele estar
> **dentro del ráster de la regleta**. Resultado medido: en la página 56 el cable magenta va del
> borne `+24` de `CC1` a `CC2` (un puente conector→conector), los rótulos de `CC1` no existen en
> `words`, y el único texto a ≤25 pt es `PISO SUPERIOR` —que pertenece a **otro** cable—, así que
> se emitió `PISO SUPERIOR -> CC2`, una conexión que no está dibujada; en la página 97 se emitió
> `PUERTAS FRONTALES -> PESTLLOS TECHO CABINA`, dos dispositivos reales que ningún cable une.
> Añade dos guardas: **(a)** si el extremo cae **dentro del `bbox` de una imagen** y la etiqueta
> candidata cae **fuera** de esa imagen, no emitir — `images[].bbox` está en el contrato de la
> Fase 2 desde I-07 y hoy no se usa; **(b)** ignorar como extremo cualquier etiqueta con
> `rotated: true`. Fixture y aserción explícita por cada una de las **cuatro** aristas falsas
> (56, 61, 67, 97) que deben pasar a `[]`. Y aserción explícita de que **no** rompes las dos
> correctas más expuestas a la guarda (a): **pág. 3 `LIMITADOR ↔ CONECTOR AI`** y **pág. 63
> `ALUMBRADO CABINA ↔ J12`**, donde el extremo también cae sobre una foto — la diferencia es que
> ahí la etiqueta rotula **esa misma** imagen. Mídelo, no lo supongas. **No cambies
> `TERMINAL_TOLERANCE_PT` (medido en I-09), ni el corte de ruido de la Fase 2, ni
> `MAX_CHAIN_SEGMENTS` (I-16 midió que ninguno compra cobertura).** Registra el delta: cuántas de
> las 23 sobreviven y si aparece alguna nueva.

**Gate A-bis · Opus** — ✅ **ya ejecutado y superado (I-26); no hace falta re-lanzarlo**
> Ejecuta el Gate A-bis de `<PLAN>` (requiere 3b mergeada). Re-corre `script/gate_a/run.rb` y
> `script/gate_a/overlay.py` sobre las 98 páginas de `SEGURIDADES 1.1-1.pdf` y **actualiza
> `docs/rag/gate_a_medicion_topologia.md` en el sitio**, no crees un archivo nuevo: ese informe es
> además la verdad-terreno de la Fase 8 y tiene que seguir siendo uno solo. Usa **la misma muestra
> de 11 páginas** —3, 17, 22, 39, 44, 56, 61, 67, 76, 91, 97, que cubren 10 secciones— porque su
> verdad-terreno humana ya está escrita ahí (153 relaciones contadas a mano con visión) y así el
> antes/después es comparable; no la rehagas. Revisa con visión **todas** las aristas que emita el
> derivador, no una muestra: dibuja cada polilínea sobre la página rasterizada con
> `script/gate_a/overlay.py` y compárala con el cable realmente trazado. **Umbral sin cambios: ≥85 %
> de aristas correctas y 0 incorrectas.** Si vuelve a fallar, para y registra el hallazgo. Si pasa,
> la Fase 4 **sigue sin quedar autorizada automáticamente**: expón la **decisión humana #4** al
> dueño del producto (¿se ejecuta la Fase 7 con T1 solo o se espera a T2?) con el número de
> precisión nuevo y el recall del 4,6 % en la mano, y **espera respuesta escrita** en el plan.
> *(Hecho: respondida el 2026-08-01, opción B.)*

**Fase 4 · Sonnet** — ✅ **ya ejecutada y cerrada (`9f9d611`, I-31, I-32); no hace falta re-lanzarla**
> ⚠️ **Si re-lees este prompt para otro propósito** (auditoría, referencia, re-ejecutar tras un
> revert): dos instrucciones de abajo **no son lo que se implementó**, y I-31/I-32 explican por
> qué. **(1)** donde dice "`section_path` tiene 2 niveles, no 3", lo construido es de **un solo
> nivel** (`[section_identity]`) — el emparejador título-de-página↔viñeta-de-divisor que daría
> `MODELO` quedó fuera de alcance; el invariante `section_identity == section_path.first` se
> sostiene igual. **(2)** las aristas `TOPOLOGY_EDGE` sólo se renderizan hoy en la ruta
> **síncrona** (`SingleFileChunkingService`/`pdf_mixed`) — la ruta asíncrona
> (`ManualBatchIngestionService`, la que Fase 7 planea reutilizar vía `manual_batch_v1`) sólo hila
> el `layout_digest` de contexto, no las aristas. Ver la nota ⚠️ revisado en I-31 dentro de la
> sección de la Fase 4 y de la Fase 7 para el detalle. El resto del prompt histórico queda abajo
> tal cual se ejecutó.
>
> Ejecuta la Fase 4 de `<PLAN>`. El **Gate A-bis está aprobado** (I-26: 19/19 correctas, 0
> incorrectas; el Gate A original **no** se superó), pero **antes de escribir una línea comprueba
> que "Decisiones humanas pendientes" #4 sigue diciendo **opción B**: mergeas con el flag
> apagado y **no ejecutas la Fase 7**. Ésa es la respuesta escrita; no la amplíes. Lee antes I-13, I-14, I-17, I-26, I-27, I-29 y la Ruta de remediación.
> Tres cosas medidas que la redacción del contrato tiene que respetar: `from`/`to` **no son
> direccionales** (I-11) **ni exhaustivos** — 3 de las 19 aristas omiten dispositivos intermedios
> del mismo lazo (I-29) — y el `evidence` de la pág. 12 cita un `bbox` inflado por espacios sin
> tinta (I-27). Dos cambios respecto de lo escrito
> arriba en la fase: **`section_path` tiene 2 niveles, no 3** (`[MARCA, MODELO]`; las viñetas del
> divisor son hermanas, no anidadas — I-17), y **presupuesta ~0,2 aristas por página, no 12** (el
> máximo medido en cualquier página es 2, así que el desborde de chunk no se activa en este
> documento). El invariante `section_identity == section_path.first` no cambia. Sube el contrato de ingesta a
> `field_records_v8` y añade el registro `TOPOLOGY_EDGE` con la forma exacta escrita en
> "Decisiones de diseño fijadas" — **reutiliza la gramática `FIELD_RECORD` existente, no inventes
> un bloque nuevo**, y respeta cada elección de esa forma, que es portante (el `->` de `ACTION`
> hace que la línea satisfaga `reject_unsupported_connection_claims`; `DERIVATION` es enum cerrado
> vía `allowlisted_value`; `EVIDENCE` no puede ir vacío). Archivos: `batch_chunking_prompt.rb`,
> `batch_results_parser_service.rb`, `chunk_merger_service.rb`, `rag/field_record_parser.rb`,
> `single_file_chunking_service.rb`, `manual_batch_ingestion_service.rb`, más el flag
> `INGESTION_LAYOUT_DIGEST_ENABLED`. **Decisión que no puedes cambiar: las aristas no son salida
> del modelo.** Se derivan en Rails y se renderizan en Rails; el digest va en contenido de
> **usuario**, sólo lectura; y `validate_field_record!` debe **rechazar con `ParseError`** un
> `TOPOLOGY_EDGE` con `method: leader_line` emitido por el modelo. Ese airlock es lo que hace
> verdadera la procedencia que la Fase 6 va a autorizar. Invariantes con test:
> `section_identity == section_path.first`; exactamente **una** etiqueta de sección prepuesta a
> los aliases; `RECORD_ID` idempotente; tope de 12 aristas por chunk con desborde a chunk hermano;
> y con flag apagado, cuerpos y sidecars **byte-idénticos** a v7.

**Fase 5 · Opus** — ✅ ejecutada y cerrada en `2b3ff19` + `396b334` (I-34 … I-38). El prompt queda como
registro histórico; lo que se decidió y lo que se midió está en la sección de la Fase 5 y en el
Registro, no aquí.
> ⚠️ **Antes de escribir una línea, lee "revisado en I-31" dentro de la sección de la Fase 5 y de
> la Fase 4.** La Fase 4 sólo hiló `topology_edges` hasta `BatchResultsParserService` en la ruta
> **síncrona** (`SingleFileChunkingService`/`pdf_mixed`); la ruta asíncrona
> (`ManualBatchIngestionService`, Batch API) hoy sólo lleva el `layout_digest` de contexto, no las
> aristas — no hay dónde persistirlas entre el envío del batch y `IngestManualBatchResultsJob`,
> que las parsea mucho después y sin el binario de la página. "Emite los mismos registros v8 con
> `method: vision`" (abajo) es cierto del *formato*, pero **decide explícitamente por cuál ruta
> corre T2** antes de diseñar el prompt de relaciones: si reutilizas la ruta síncrona, el hilado ya
> existe; si necesitas la asíncrona (la que Fase 7 planea usar para el shadow ingest real), tienes
> que resolver tú el mismo hueco que I-31 dejó sin dueño — probablemente una capa de persistencia
> keyed por `custom_id`/página. No lo des por resuelto porque el flag ya existe.
>
> Ejecuta la Fase 5 de `<PLAN>` (requiere Fases 1 y 4). Construye el tier T2 de visión, que es lo
> que da la capacidad **general** para documentos sin vectores que trazar. Crea
> `app/services/pdf_page_rasterizer.rb` con `Vips::Image.pdfload_buffer` — libvips ya es
> dependencia, pero **verifica primero** que el libvips de `Dockerfile:19` traiga
> `VipsForeignLoadPdfBuffer`; si no lo trae, es un hallazgo y una línea de apt. Usa los bboxes de
> la Fase 2 para recortar cada imagen pequeña y enviarla junto a su etiqueta adyacente: eso es lo
> que resuelve el reconocimiento de componentes pequeños que son parte de un subconjunto. Para el
> prompt de relaciones **reutiliza la forma `from`/`to`/`evidence` que ya existe** en
> `app/prompts/field_photo_prompt.rb:55-61` (`documented_connections`); no inventes schema. Emite
> los mismos registros v8 con `method: vision`. DPI justificado, no mágico. Flag
> `INGESTION_VISION_TIER_ENABLED`. Nunca visión en runtime: sólo en ingesta.

**Gate B · Opus** — ✅ **ejecutado y cerrado (2026-08-02, I-39 … I-43).** El prompt queda como
registro de lo que se encargó. Resultado: **NO SUPERADO en relaciones** (88,2 %, LI 81,6 % < 85 %),
**SUPERADO en identidad de componente** (38/38, LI 92,4 %); degradación aplicada tras el flag
`INGESTION_VISION_TIER_RELATIONS_ENABLED`. Informe:
`docs/rag/gate_b_calibracion_vision.md`. **No lo re-ejecutes desde cero**: lo que queda pendiente es
medir `vision_topology_v3` (escrito, sin medir — se agotó el saldo de la cuenta, I-42) y, si se
quiere atacar el modo de fallo real, la Fase 5b propuesta en I-40.
> ⚠️ **revisado en I-34, I-35 e I-36.** Lee esas tres entradas del Registro y el ⚠️ de la sección del
> Gate B antes de empezar: la Fase 5 está cerrada (`2b3ff19`) y ya te deja hechas cuatro cosas que el
> párrafo de abajo te pide construir. **(1)** La política de conflicto "T1 gana" **ya está
> implementada** (`VisionTopologyExtractor#drop_traced`): la confirmas o la cambias, no la escribes.
> **(2)** El coste por página **ya está medido** en vivo: $0,0675-0,0796 (~5 400 tokens de entrada,
> ~1 700 de salida), ~$5,40 por las 80 páginas T2 en API directa; lo que falta es el coste de tu
> propia corrida. **(3)** Hay una línea de log `vision_topology_page` por página con tokens, DPI,
> crops y **embudo de rechazos** — el embudo del Gate A, para T2 — y la huella del prompt, que es lo
> que hace atribuible cada medición a la versión exacta del texto que la produjo. **(4)** T2 **no ve**
> las aristas de T1 y no debe verlas: es lo que hace que esta medición mida a un lector y no a un
> copista. Además hereda dos problemas medidos que sí son tuyos: extremos **compuestos** que no están
> impresos (`J10-3`, I-36) y **precisión desigual por tipo de lámina** (la página 17 se lee casi
> perfecta; la 63 emite un mismo borne hacia dos dispositivos con dos colores de cable). Mide por
> tipo de lámina, no en agregado. Y ojo con I-35: T2 **no es determinista** — dos corridas de la
> página 17 dieron 19 y 20 relaciones —, así que correr la misma página dos veces es la forma más
> barata de estimar su varianza antes de fijar un umbral. Y por **I-37**: T2 corre por la ruta
> **asíncrona** (`ManualBatchIngestionService`), la única que producción usa; si conduces la ingestión
> real, la llamada de visión **igual paga API directa** (I-38): sale por ClaudeChunkingClient antes del
> envío del batch, así que el 50 % de descuento del Batch cubre el chunking y no la visión — ~$0,0796 por
> página en cualquier caso, ~$5,40 por las 80. Y las llamadas van en serie antes del envío (~40-50 min
> para 98 páginas). Medir llamando a `VisionTopologyExtractor.derive` desde tu propio script no cambia el
> precio unitario; sólo te deja controlar el paralelismo.
>
> 💰 **Presupuesto fijado por el dueño del producto: $15 en total, y no lo excedas sin preguntar.**
> Con el coste medido ($0,0796/página, API directa) eso son ~188 corridas de página. El conjunto de
> medición son **~25 páginas, no 80**: las **11** con verdad-terreno humana (153 relaciones, Gate A
> §5) más las **18** donde T1 emite algo, con solape. Una pasada sobre esa unión cuesta ~**$2**, así
> que el presupuesto da unas **7 pasadas**: reparte entre iteración del prompt, la corrida final
> puntuada y 2 repeticiones para estimar la varianza de I-35. **Itera en API directa** (segundos por
> página). Ojo: **no hay versión barata de la visión** — no existe hoy una ruta de Batch para T2
> (I-38), así que una pasada sobre las 80 páginas cuesta ~$6,40 y se comería el 43 % del presupuesto.
> Piénsalo dos veces antes de hacerla; el conjunto de ~25 páginas es donde está la señal. Registra el
> gasto real en el informe.
>
> ⚠️ **El límite de este gate no es el dinero, es el criterio humano.** En las ~69 páginas sin
> verdad-terreno, T2 va a emitir relaciones que nadie puede juzgar sin mirar la lámina con visión. Los
> $15 pagan las llamadas, no el juicio. Así que **mide precisión y recall sobre las 11+18** y trata el
> resto como **cobertura**, no como precisión — y dilo así en el informe en vez de dar un porcentaje
> agregado que mezcle lo verificado con lo no verificable.
>
> 🎯 **Umbral, fijado por el dueño del producto y antes inexistente en el plan: precisión de T2
> > 85 %, afirmada con 95 % de confianza.** La tabla de tamaños de muestra está en la sección del
> Gate B: **19** relaciones juzgadas si no encuentras ningún error, **30** con 1, **40** con 2, **50**
> con 3, **68** con 5 (Clopper-Pearson, límite inferior al 95 %). Juzgar significa revisar cada
> relación **una a una contra la lámina renderizada**, como el Gate A-bis revisó las 19 aristas de T1
> — no contra otra salida del modelo. **Reparte la muestra a propósito entre los dos tipos de lámina
> medidos** (regleta frontal tipo pág. 17, donde T2 se lee casi perfecta, y conector doble tipo pág. 63,
> donde I-36 encontró un borne saliendo a dos dispositivos con dos colores de cable) y **publica el
> desglose por tipo además del agregado**: una muestra sin láminas tipo 63 da un número optimista y no
> mide lo que falla.
>
> Ejecuta el Gate B de `<PLAN>`. En las 80 páginas donde T1 (geometría determinista) y T2 (visión)
> aplican a la vez, usa las aristas de T1 como **verdad-terreno gratis** para medir T2 y escribe
> `docs/rag/gate_b_calibracion_vision.md` con: precisión y recall de T2 contra T1; **qué ve T2 que
> T1 no puede ver** (relaciones en foto ráster, identidad de componentes pequeños, agrupaciones
> semánticas) — aquí se responde empíricamente la pregunta que originó el Defecto 2, si Opus habría
> captado relaciones que Sonnet aplanó; y coste real por página, medido. Itera el prompt de T2
> hasta alcanzar umbral. Fija la política de conflicto: **T1 gana siempre**, T2 sólo aporta lo que
> T1 no cubre. Si T2 no alcanza precisión suficiente, **limítalo a campos no-relacionales**
> (identidad de componente, calidad de imagen) y deja las relaciones sólo en T1; esa degradación
> es aceptable y se documenta como límite conocido del producto.

**Fase 6a · Opus**
> Ejecuta la Fase 6a de `<PLAN>`. Es un **endurecimiento** de `app/services/rag/answer_safety_processor.rb`
> y va **antes** de la relajación de 6b. Hoy una respuesta puede encadenar `A -> B` a partir de
> `A -> X` y `B -> X` cuando los nombres no llevan dígitos: `IDENTIFIER_PATTERN` (:18-30) matchea
> `X…`, `CN-\d`, `B\d`, `C\d`, `[DLT]\d`, `LED-?\d` pero **nunca `CONECTOR AI`/`AG`**, así que el
> guard ni se dispara. Añade una comprobación agnóstica del corpus: rechaza cualquier línea con
> `->`/`conect…` cuyo par de extremos no sea un par de substrings de alguna línea `ACTION:` de la
> evidencia. **No extiendas `IDENTIFIER_PATTERN`**: es sitio congelado en
> `test/architecture/no_hardcoded_equipment_test.rb`. Los 42 casos de rúbrica deben seguir verdes.

**Fase 6b · Sonnet**
> Ejecuta la Fase 6b de `<PLAN>` (requiere 6a mergeada). Reemplaza
> `app/prompts/bedrock/generation.txt:35-39` por el párrafo que está escrito **verbatim** en la
> Fase 6 del plan; no lo reescribas ni lo resumas. Es la única relajación del contrato de
> seguridad de todo el plan, y funciona porque está anclada a un tipo de registro que sólo la
> ingesta puede escribir. El trabajo real son los controles negativos; están enumerados en la
> Definición de terminado y el que importa es el segundo: `"LIMITADOR -> CONECTOR AI"` debe
> **sobrevivir** cuando la evidencia trae el bloque `TOPOLOGY_EDGE` y **ser rechazado** cuando la
> evidencia sólo trae las dos etiquetas en líneas separadas. Verifica también que
> `$output_format_instructions$` sigue siendo lo último del prompt (romperlo ya colapsó la
> generación tres veces) y que el párrafo nuevo aparece exactamente una vez. Este cambio es
> demostrablemente inerte al desplegarse: no existe ningún `TOPOLOGY_EDGE` en el índice todavía,
> así que el delta esperado es cero.

**Fase 5b · Opus — el experimento del zoom** — ✅ **EJECUTADO (I-47, I-48). No lo relances.**
> ⚠️ **revisado en I-47.** Este prompt ya se ejecutó el 2026-08-02. Resultado: **hipótesis
> refutada**, 246/278 = 88,49 %, LI 84,14 % < 85 %, el tipo C no se mueve y los tipos A y B
> empeoran. `INGESTION_VISION_TIER_ZOOM_TILES` sigue apagado. Coste $3,7559. Se conserva el texto
> porque documenta la receta de juicio, no porque haya que repetirla. Si alguien lo relanza, que
> sea con una hipótesis nueva y fijando el prompt (I-48).

> Copia y pega esto tal cual.
>
> Ejecuta la **Fase 5b** de `docs/rag/plan_conocimiento_visual.md`. Antes de nada lee esa sección
> entera, el **§10 y el §2 del informe `docs/rag/gate_b_calibracion_vision.md`**, y las entradas
> **I-39, I-40 e I-44** del Registro. El código **ya está escrito y testeado**: `PdfPageRasterizer#tiles`,
> el flag `INGESTION_VISION_TIER_ZOOM_TILES` y el bloque `ZOOM n of 6` del prompt. **No lo reescribas.**
> Tu trabajo es **medir y juzgar**, que es lo único que falta.
>
> Corre exactamente esto:
> ```bash
> GATE_B_ZOOM_TILES=true \
> GATE_B_PAGES=3,11,12,14,17,22,25,39,44,52,56,61,63,64,67,76,77,78,91,93,94,95,97 \
> GATE_B_OUT=tmp/gate_b_5b.json GATE_B_LABEL=fase5b GATE_B_THREADS=4 \
>   bin/rails runner script/gate_b/run.rb
> ```
> Después **juzga a mano**, con visión, contra la lámina renderizada a 150 dpi
> (`pdftoppm -f N -l N -r 150 -png "<PDF>" tmp/gate_b_png/pN`), ampliando la fila de bornes a 300 dpi
> cuando haga falta —`pdftoppm -r 300 -png -x X -y Y -W W -H H`—, con **la regla de juicio del §1.2
> del informe, sin cambiarla**: correcta = hay conductor entre los dos extremos, directo o por
> intermedios **que la propia `evidence` nombra**. Nunca juzgues contra la salida anterior del modelo.
>
> Publica el desglose **por tipo de lámina** (A: regleta frontal tipo pág. 17 · B: conectores
> pequeños tipo pág. 97 · C: regleta densa tipo págs. 63/78/93) al lado de los números del §2 del
> informe, con el límite inferior de Clopper-Pearson al 95 % de cada uno. La predicción escrita antes
> de medir es que **sólo el tipo C se mueve**; si no se mueve, la hipótesis está refutada y **eso
> también hay que escribirlo**, con esas palabras.
>
> Enciende `INGESTION_VISION_TIER_ZOOM_TILES` **sólo** si el límite inferior agregado supera el 85 %.
> Anota el coste real. Añade tu entrada `I-NN` al Registro y actualiza el informe del Gate B con una
> sección nueva, sin borrar la medición de v1 — las dos tienen que poder compararse.

**Medición de `vision_topology_v3` · Opus** — ✅ **CERRADO DE REBOTE (I-48). Ya no cuesta nada.**
> ⚠️ **revisado en I-48.** La corrida de la Fase 5b usó `vision_topology_v3` (fp `36f8c3bb…`), así
> que v3 quedó medido sobre las mismas 23 páginas sin gasto adicional: arregla la confusión
> componente/número de pieza (pág. 39) y el cruce `71`/`ZN` (pág. 93) **sin** la pérdida de
> cobertura que hundió a v2 (la pág. 97 sube de 14 a 21 relaciones correctas, en vez de caer a 4).
> El precio de esa ganga es que el experimento del zoom queda **confundido**: no se puede separar
> el efecto de v3 del de las teselas. No relances esto; si alguna vez hace falta desacoplarlos,
> corre teselas **con v1**.

> Copia y pega esto tal cual.
>
> Lee **I-42** del Registro y el **§8 del informe** `docs/rag/gate_b_calibracion_vision.md`.
> `vision_topology_v3` (huella `36f8c3bb3a8d…`) está en el repositorio **como texto activo y sin una
> sola llamada medida**: se escribió cuando la cuenta se quedó sin saldo. Mídelo antes de que nadie
> se fíe de él.
>
> ```bash
> GATE_B_PAGES=3,11,12,14,17,22,25,39,44,52,56,61,63,64,67,76,77,78,91,93,94,95,97 \
> GATE_B_OUT=tmp/gate_b_v3.json GATE_B_LABEL=v3 GATE_B_THREADS=4 \
>   bin/rails runner script/gate_b/run.rb
> ```
> Misma regla de juicio del §1.2, mismo desglose por tipo. Compara contra v1 (§2) y contra v2 (§8.2).
> **Si v3 no mejora a v1, vuelve el prompt a v1**: una versión sin medir en producción es deuda, y v1
> es la única con 102 relaciones juzgadas detrás. Sea cual sea el resultado, quita la advertencia de
> "SIN MEDIR" del comentario de `CONTRACT_VERSION` y sustitúyela por el número.
>
> Se puede combinar con la Fase 5b en una sola corrida (v3 + teselas) para ahorrar dinero, **pero
> entonces no sabrás cuál de los dos cambios movió el número**. Si hay saldo, córrelas por separado.

**Fase 7 — RUNBOOK. Qué modelo, qué prompt, en qué orden.**

> ✅ **DESBLOQUEADA.** Decisión humana #6 respondida por el dueño el 2026-08-02: **opción (a)**.
> No preguntes otra vez, no te detengas. Lo autorizado, textual, en "Decisiones humanas
> pendientes" #6.
>
> **Esta entrada estaba escrita como un párrafo con todo mezclado y era inejecutable. Ahora son
> cinco pasos con dueño.** Copia y pega **sólo el bloque del paso que estés haciendo**.

| Paso | Quién | Coste | Reversible |
|---|---|---|---|
| ~~1~~ · Escribir el script | ✅ **HECHO** — Sonnet (prompt A) | ~$0 | sí, es código |
| ~~2~~ · Revisar el script antes de que toque nada | ✅ **HECHO 2026-08-02** — Opus (prompt B) → **I-49**, 4 defectos corregidos | bajo | sí |
| 3 · Correr **6 páginas** | **tú, en la terminal** | ~$0,40 | sí (escribe bajo un uid nuevo) |
| 4 · Go/no-go del diff con visión | **Opus**, una vez (prompt C, reescrito en I-49) | medio | — es la decisión |
| 5 · Correr **98 páginas** + rúbricas + rollback | **tú, en la terminal** | ~$5,18, o **~$0 sin visión** (I-49) | sí (ver "Reversibilidad") |

**Nunca** le des el prompt A a un modelo con acceso a producción, ni el paso 3 a un modelo: el
paso 3 y el 5 son comandos que corres tú.

---

**PASO 1 · PROMPT A → Sonnet** *(escribir código, sin tocar nada remoto)*

✅ **EJECUTADO.** `script/shadow_ingest_v8.rb` + `test/scripts/shadow_ingest_v8_test.rb` escritos.
⚠️ **revisado en I-49:** el paso 2 encontró cuatro defectos y el **Protocolo de traspaso no se
cumplió** (sin entrada en el Registro, sin commit, archivos sin trackear). Si vuelves a usar este
prompt para otro script, añádele: *"la predicción de conteo tiene que declarar sus supuestos"*,
*"no cambies el adaptador de ActiveJob del proceso"* y *"al terminar, aplica el Protocolo de
traspaso completo: entrada `I-NN`, edición en el sitio de lo que invalides, y commit"*.

> Escribe `script/shadow_ingest_v8.rb` siguiendo la Fase 7 de
> `docs/rag/plan_conocimiento_visual.md`. **No ejecutes nada contra AWS ni contra Bedrock: sólo
> escribes el script y sus tests.** Si una credencial falta, es correcto que falte.
>
> Contrato del script, no negociable:
> - **Nunca borra.** Ni `delete_object`, ni `delete_prefix`, ni `delete_objects`. Si escribes una
>   llamada de borrado, has fallado la tarea.
> - Escribe en `bulk_chunks/<account>/<uid_nuevo>/` bajo un **segundo** `KbDocument`, dejando los
>   97 chunks actuales indexados y consultables.
> - Gate de confirmación por ENV (`SHADOW_INGEST_CONFIRM=1`) y `ACCOUNT_ID` parametrizado — hoy es
>   un literal `1` en los scripts existentes; no lo copies como literal.
> - Ingesta por `manual_batch_v1`, **no** `web_v1`, para que las claves codifiquen la página.
> - Flags: `INGESTION_VISION_TIER_ENABLED=true`, `INGESTION_VISION_TIER_RELATIONS_ENABLED` y
>   `INGESTION_VISION_TIER_ZOOM_TILES` sin tocar (apagados).
> - Acepta `SHADOW_INGEST_PAGES` para correr un subconjunto (lo usaremos con 6 páginas primero).
> - Imprime, **antes** de escribir nada: cuántos chunks va a crear y por qué difiere de 97.
>
> Antes de escribir una línea, lee en ese mismo documento la nota `⚠️ revisado en I-31` de la Fase
> 4: `ManualBatchIngestionService` **no hila las aristas de topología a través del Batch API**, así
> que si lo reutilizas tal cual el shadow ingest no indexará ningún `TOPOLOGY_EDGE` aunque el flag
> esté encendido. **Decide cómo cierras ese hueco y escríbelo en un comentario de cabecera del
> script.** Ojo: I-34/I-37 dicen que la capa de persistencia (`page_topology_edges` en
> `web_manual_batches`) **ya existe** — reutilízala, no la construyas.
>
> Entregable: el script, sus tests, `bin/rails test` y `bin/rubocop` verdes. **Cero llamadas
> remotas.**

---

**PASO 2 · PROMPT B → Opus** *(revisar antes de que el script toque producción)*

> Revisa `script/shadow_ingest_v8.rb` contra la Fase 7 de
> `docs/rag/plan_conocimiento_visual.md`. **No lo ejecutes.** Cinco preguntas, respóndelas con
> línea y número:
> 1. ¿Hay **alguna** ruta de código que borre algo en S3 o en el KB? Incluye llamadas indirectas a
>    servicios existentes.
> 2. ¿Escribe bajo un `uid` **nuevo**, sin tocar los 97 chunks actuales?
> 3. ¿Cómo cerró el hueco de I-31? ¿Llega de verdad un `TOPOLOGY_EDGE` al cuerpo del chunk, o sólo
>    está el flag encendido?
> 4. ¿El conteo de chunks que imprime es una predicción real o un `count` a posteriori?
> 5. ¿`ACCOUNT_ID` sigue siendo un literal en algún sitio?
>
> Si alguna respuesta es mala, **di qué línea cambiar**; no lo arregles tú.

---

**PASO 3 · TÚ, en la terminal** *(6 páginas)*

⚠️ **revisado en I-49.** El comando de aquí **omitía `ACCOUNT_ID`** y el script aborta sin él por
contrato (no tiene default, y no puede tenerlo: el literal `1` es justo lo que la Fase 7 prohíbe).
Corregido abajo.

```bash
SHADOW_INGEST_CONFIRM=1 ACCOUNT_ID=1 SHADOW_INGEST_PAGES=3,17,63,78,93,97 \
INGESTION_VISION_TIER_ENABLED=true \
  bin/rails runner script/shadow_ingest_v8.rb 2>&1 | tee tmp/shadow_v8_6p.log
```

Guarda el log. Si el script pide borrar algo, **córtalo**: no cumple el contrato.

**Lo que el script imprime antes de escribir nada, y que tienes que mirar:**

- **`writing to:`** — bucket, KB y data source resueltos. Si tu shell tiene un `.env` cargado, el
  script **respeta tu ENV** y avisa con `⚠️ NOT the Fase 7 target`. Si ves ese aviso, Ctrl-C.
- **`T1 edges predicted per page`** — de las 6 páginas del comando, sólo **4 llevan arista T1**:
  p3 (2), p63, p78, p93 (1 cada una). **p17 y p97 emiten 0** (Gate A-bis, `gate_a_medicion_topologia.md:296,305`).
  Que sus cuerpos salgan sin `TOPOLOGY_EDGE` es lo correcto, no un fallo.
- **`predicted chunks to create: N (floor …)`** — es un **suelo**, no una igualdad. Ver I-49.
- **El aviso de visión** — T2 se factura y **no aporta ni un registro**. Ver I-49; si no quieres
  pagarlo en el ensayo, quita `INGESTION_VISION_TIER_ENABLED=true` y el script te lo dirá al
  abortar (el flag es obligatorio por la decisión #6; si decides saltártelo, es una decisión tuya
  que hay que registrar, no un bug).

---

**PASO 4 · PROMPT C → Opus** *(go/no-go — es la única decisión de la fase)*

⚠️ **revisado en I-49.** Las preguntas 1 y 3 estaban mal calibradas y habrían producido un NO-GO
falso: pedían `TOPOLOGY_EDGE` en los 6 chunks cuando sólo 4 páginas llevan arista, y trataban la
predicción de conteo como una igualdad cuando es un suelo. Reescritas abajo, y añadida una quinta
pregunta sobre el gasto de visión.

> Go/no-go de la Fase 7 de `docs/rag/plan_conocimiento_visual.md`, sobre la corrida de 6 páginas
> (`tmp/shadow_v8_6p.log`, documento shadow ya escrito). **No corras las 98: eso lo decide esta
> revisión.** Lee antes la entrada **I-49** del Registro de hallazgos: acota qué es fallo y qué no.
>
> 1. Lee el **cuerpo escrito** de los chunks nuevos, no el log. `TOPOLOGY_EDGE` debe aparecer en
>    los de **p3 (2 aristas), p63, p78 y p93 (1 cada una)** — y **en ninguno más**. **p17 y p97
>    emiten 0 aristas T1** por el Gate A-bis (`gate_a_medicion_topologia.md:296,305`), así que sus
>    cuerpos salen sin topología y **eso es correcto**. El log imprime la lista esperada bajo
>    `T1 edges predicted per page`; compárala contra lo escrito en S3, no contra tu expectativa.
>    Fallo real: que falte una arista en una página que sí la predijo, o que aparezca una en una
>    página que no.
> 2. Compáralos **con visión** contra la lámina renderizada
>    (`pdftoppm -f N -l N -r 150 -png "<PDF>" tmp/p`). ¿Lo escrito describe la página?
> 3. El conteo predicho es un **suelo, no una igualdad**: asume 1 chunk de modelo por página, y el
>    pipeline admite varios (`chunk_p<página>_<ordinal>`). Escrito **por encima** del suelo →
>    normal, di en qué página se partió y sigue. Escrito **por debajo** → eso sí hay que explicarlo
>    antes de seguir (lo esperable es que `PageRelevanceFilter` descartara una página objetivo;
>    búscalo en el log, línea `ManualBatchIngestionService filter: pN drop`).
> 4. **¿Qué aportó la visión?** Abre los cuerpos y busca cualquier registro con
>    `DERIVATION: vision`. La respuesta esperada es **cero** (I-49): con
>    `INGESTION_VISION_TIER_RELATIONS_ENABLED` apagado, `drop_relations` devuelve `[]` y
>    `documented_components` lo descarta `ManualBatchIngestionService`. Si es cero, dilo explícito
>    en el veredicto y **pronúnciate sobre el PASO 5**: correr las 98 con visión cuesta ~$5,18 y no
>    indexa nada de T2; sin visión son ~$0 y el documento escrito es idéntico. Si encuentras algún
>    registro `vision`, entonces I-49 es incorrecto y eso es el hallazgo principal de tu revisión.
> 5. Veredicto explícito: **GO** o **NO-GO**, con la razón en una frase, y la recomendación de
>    coste del punto 4.
>
> **Contexto que ya sabes y no es un hallazgo:** el delta de precisión de esta fase es ≈ 0, está
> previsto por escrito en la decisión #6. Que p17 y p97 no traigan aristas tampoco lo es. Que el
> conteo supere el suelo tampoco. Lo que sí es un fallo: que el recall **baje**, que falte una
> arista en una página que la predijo, o que el conteo quede **por debajo** del suelo sin
> explicación.

---

**PASO 5 · TÚ, en la terminal** *(98 páginas, sólo si el paso 4 dijo GO)*

⚠️ **revisado en I-49.** También le faltaba `ACCOUNT_ID`. Y antes de gastar los ~$5,18: lee el
punto 3 de I-49 — con las relaciones apagadas, **T2 no escribe nada** en los chunks. Si el A/B ya
no tiene sujeto de visión, la corrida honesta es sin `INGESTION_VISION_TIER_ENABLED` y son ~$0.

```bash
SHADOW_INGEST_CONFIRM=1 ACCOUNT_ID=1 INGESTION_VISION_TIER_ENABLED=true \
  bin/rails runner script/shadow_ingest_v8.rb 2>&1 | tee tmp/shadow_v8_full.log
```

Después, sobre **ambos** documentos (el actual y el shadow):

```bash
bin/rails runner script/rag_seguridades_benchmark.rb      # las 42 rúbricas
bin/rails runner script/rag_seguridades_recall_probe.rb   # rank por caso, antes/después
```

**El riesgo principal del plan es que la topología diluya el embedding y baje el recall**, así que
mira el **rank por caso**, no sólo pass/fail. Y prueba el rollback antes de dar la fase por buena.

---

**Reversibilidad — actualizado el 2026-08-02, el dueño habilitó el versionado**

Verificado en vivo: `aws s3api get-bucket-versioning --bucket multimodal-source-destination` →
`{"Status": "Enabled"}`. Qué cambia y qué no:

- **Cambia:** un borrado accidental ya **no es una pérdida definitiva**. S3 pone un delete marker y
  la versión anterior se puede restaurar. El escenario "alguien corre `delete_prefix` y nos
  quedamos sin los 97 chunks" pasa de catastrófico a recuperable.
- **No cambia:** restaurar objetos **no restaura el índice de Bedrock**. Habría que restaurar las
  versiones *y* resincronizar el data source, con la ventana de piloto caída mientras tanto. Y no
  deshace el otro daño de `script/reingest_seguridades_2026-07-25.rb`, que no fue borrar sino
  **re-trocear peor**: su corrida bajó la precisión de 62/88 a 57/88. Restaurar el bucket no
  desharía eso.
- **Por tanto la regla se queda, con el motivo corregido:** el script de la Fase 7 **nunca borra**,
  y `reingest_seguridades_2026-07-25.rb` **no se re-ejecuta**. Ya no porque sea irreversible, sino
  porque recuperarlo cuesta trabajo manual y downtime, y porque el daño medido no estaba en el
  borrado.

---

**Notas heredadas que siguen valiendo** *(I-35, I-37, I-38, I-41, I-43)*

- El A/B **cambia de sujeto**: ya no compara "con y sin relaciones de visión" sino "con y sin
  identidad de componente", más las 19 aristas de T1.
- La visión se paga igual: **~$5,18** por las 80 páginas T2, **API directa, no Batch** (I-38 — la
  llamada se resuelve antes del envío del batch, así que el descuento del 50 % cubre el chunking y
  no la visión). Cuenta **40-50 minutos** de llamadas en serie antes del envío (I-37).
- El `RECORD_ID` de una arista `vision` **no es idempotente** (I-35), así que un re-run no es un
  no-op: **lee el delta por conteo, no por identidad de registros**. Con las relaciones apagadas
  esto casi no muerde, porque no hay `evidence` de modelo en ninguna huella.
- Si algún día se reactivan las relaciones: `drop_traced` casi no se dispara (I-41), así que sin
  normalizar el extremo (`X114 1` → `X114`) el mismo hecho entra dos veces en el chunk. Y el no
  determinismo está acotado a las relaciones **en serie**; las directas fueron reproducibles byte a
  byte (I-43).

**Fase 8 · Sonnet**
> ⚠️ **revisado en I-49 — el campo nuevo que I-39/I-40 mandaban evaluar tampoco es evaluable
> todavía.** `documented_components` **no llega a ningún chunk**: `topology_for_page`
> (`manual_batch_ingestion_service.rb:194-198`) descarta `Result#components`, y su único lector en
> el repo es `script/gate_b/run.rb:93`. Sobre el documento shadow de la Fase 7 no vas a encontrar
> ni un registro de identidad de componente que puntuar. Así que la Fase 8 evalúa **T1 y sólo T1**
> —las 18 marcas del Apéndice E— hasta que alguien hile los componentes hasta el cuerpo del chunk,
> que es trabajo de la Fase 5, no tuyo. Si al empezar la Fase 8 ese hilado ya existe, verifícalo
> leyendo un cuerpo escrito antes de creerte esta nota.
>
> ⚠️ **revisado en I-39 e I-40 — el aviso de abajo se queda sin sujeto y entra un campo nuevo.** El
> Gate B apagó las relaciones de visión, así que **hoy no hay ninguna arista `vision` que citar** ni
> que convertir en `required`. Lo que sí hay que evaluar y no estaba en el plan: la **identidad de
> componente** (`documented_components`), la única salida de visión que superó el gate (38/38, LI
> 92,4 %). Su `required` es la **etiqueta impresa** (`SOBRECARGA`, `TEMPERATURA MAQUINA`), que es
> transcripción verbatim; nunca el `canonical_component`, que es prosa de modelo y arrastra el mismo
> problema de no determinismo. Y los extremos compuestos quedaron **aceptados como convención**, no
> normalizados (I-39): si vuelven las relaciones, un `required` puede ser `J10-3` aunque ese token
> no exista en el texto plano del PDF.
>
> ⚠️ **revisado en I-35 e I-36.** "Los `required` son cadenas verbatim emitidas por el digest" vale
> para T1 y **no** para las aristas de visión que la Fase 5 ya sabe emitir: su `evidence` es prosa no
> determinista y dependiente del `locale` (I-35), y sus extremos **no siempre están impresos** —
> puede emitir `J10-3` donde la página imprime `J10` y `3` por separado (I-36). Para una arista
> `vision`, usa los **extremos** y sólo después de que el Gate B decida si se normalizan. Y de I-30:
> si un caso espera una respuesta que cite una arista `vision`, la respuesta esperada necesita el
> calificador de imagen o el guardia la degrada antes de la rúbrica.
>
> Ejecuta la Fase 8 de `<PLAN>`. Congela los 42 casos actuales como gate de no-regresión —son los
> controles negativos de alucinación y la única prueba de que la Fase 6 no filtró, así que no se
> editan aserciones— y añade `script/fixtures/rag_seguridades_topology_v1.json` cubriendo las **18
> marcas** del Apéndice E, no 10 preguntas. Los `required` deben ser **cadenas verbatim emitidas
> por el digest de la Fase 2**, no regex escritas a mano: una cadena impresa citada del PDF no se
> puede tunear. Ojo con los verbatim reales, están en el Apéndice D: el PDF imprime `STOP FOSO` y
> `BOTO. REVISION`, no "STOP FONDO" ni "BOTÓN REVISIÓN", y `SERIE PUERTAS CERRRADA` lleva tres R.
> Cada patrón relajado necesita su control negativo pareado, congelado como test.

**Fase 9 · Haiku**
> Ejecuta la Fase 9 de `<PLAN>`. Con gate verde en ambas baterías, re-apunta el pin al documento
> v8 y actualiza `docs/RAG_SEGURIDADES_STATUS.md` con la nueva identidad de producción. Adjunta el
> gate. Rollback: re-apuntar el pin.

**Fase 10 · Sonnet**
> Ejecuta la Fase 10 de `<PLAN>`. **Sólo documento, sin código.** Escribe
> `docs/rag/foto_consulta_diseno.md`. Hoy `QueryOrchestratorService:109-170` corta en
> `@images.any?` antes de cualquier clasificación o retrieval y devuelve un diagnóstico que nunca
> consulta el KB, y `BedrockClient#query:55-58` hace literalmente `opts.delete(:images)`. Diseña
> el puente: `FieldPhotoAnalysisService` → etiquetas visibles y familia de placa → query de
> retrieval → `Rag::StructuredEvidenceRoute.build` reutilizado verbatim, detrás de flag, **sin
> crear nunca un `KbDocument`**. Incluye el coste del turno extra y la superficie de abstención
> nueva. Señala la sinergia con el prompt del tier T2 de la Fase 5, que resuelve el mismo problema
> de reconocimiento visual.

---

## Apéndice H — Presupuesto, saldo y cómo no quedarse a medias

Escrito porque el Gate B se cortó por esto y no por su presupuesto (I-42): **$2,2216 gastados de los
$15 autorizados, y aun así la API devolvió `credit balance is too low`.**

### La causa: una sola clave para dos consumos muy distintos

| Consumo | Qué es | Orden de magnitud |
|---|---|---|
| **Medición** | las llamadas de visión de T2 que este plan puntúa | **$1,50-3,30 por pasada** de 23 páginas |
| **El modelo que escribe el código** | la sesión de ingeniería que lee ficheros, edita, corre tests y juzga láminas con visión | **decenas de dólares** por sesión larga |

Los dos salen de la misma `ANTHROPIC_API_KEY` si no se separan, y el segundo se come al primero sin
avisar. Recargar de $10 en $10 garantiza que la próxima medición se quede a mitad.

### Qué hacer, en orden de preferencia

1. **Separar las claves.** Una clave (o un workspace aparte en la consola de Anthropic) **sólo** para
   la aplicación y las mediciones, otra para el modelo que escribe el código. Es un cambio de
   configuración, cuesta $0, y hace imposible que una sesión de ingeniería agote el presupuesto de
   una medición. **Es la recomendación.**
2. **Sacar el asistente de código de la API.** Si se le puede pagar por suscripción en vez de por
   consumo de API, deja de competir por este saldo y la clave de la aplicación se vuelve predecible.
3. **Si tiene que ser una sola clave:** cargar antes de empezar **el coste de la sesión de ingeniería
   más el de la medición**, no sólo el de la medición.

### Coste medido de cada paso pendiente

| Paso | Páginas | Coste medido/estimado | Base |
|---|---|---|---|
| ~~Fase 5b (con teselas)~~ | 23 | ~~~$3,30~~ → **$3,7559 real** | ✅ hecho (I-47): $0,1633/página, 22 813 tokens de entrada/página |
| ~~Medir `vision_topology_v3`~~ | 23 | ~~~$1,50~~ → **$0** | ✅ hecho de rebote (I-48): la corrida de 5b usó v3 |
| Las dos en una corrida | 23 | **$3,7559 gastados** | ⚠️ y pasó lo que esta fila avisaba: **no distingue qué cambio movió el número** (I-48) |
| Fase 7 con visión encendida | 98 | **~$5,20** | 80 páginas T2 × $0,0648, siempre API directa (I-38). **Con teselas serían ~$13,06** — pero el flag se queda apagado (I-47), así que la cifra vigente es $5,20 |
| Fase 7 sin visión | 98 | ~$0 | sólo T1, geometría local |

**Comprobar el saldo cuesta $0,08 y evita perder una corrida entera:**

```bash
GATE_B_PAGES=17 GATE_B_OUT=tmp/saldo.json GATE_B_LABEL=saldo bin/rails runner script/gate_b/run.rb
```

Si sale `T2=0 comp=0 crops=0 $0.0` en dos segundos, **no es un bug: es el saldo**.
`VisionTopologyExtractor#derive` rescata la excepción a propósito —un tier que no puede leer una
página no debe tumbar la página—, así que una corrida sin saldo **termina bien, con cero aristas y
coste cero**, y sólo se distingue leyendo la línea `VisionTopologyExtractor: pN failed` del log.

---

## Registro de hallazgos de implementación

Cada fase añade aquí sus hallazgos antes de entregar, y edita las fases posteriores afectadas
marcándolas `⚠️ revisado en I-NN`. Convención de `docs/rag/hallazgos_gate_piloto.md`.

| ID | Fase | Modelo | Hallazgo | Impacto en fases posteriores |
|---|---|---|---|---|
| I-01 | 0a | Cursor Grok 4.5 | H-05 cerrado: `LocaleSwitchable` pasó de `before_action` + `I18n.locale =` a `around_action :with_request_locale` + `I18n.with_locale`. Es el único `I18n.locale =` sin scope del repo; queda eliminado. Test de no-fuga en `locale_switch_test.rb`. Verificado: `bin/rails test` ×9 → 1988 runs / 0 failures cada una; `bin/rubocop` limpio (453 files). | Ninguno. 0b y fases posteriores no dependen de este archivo. |
| I-02 | 0b | Sonnet | H-03 cerrado sin tocar `word_match?`: `token_match?` gana una capa `sibling_conflict?` — dos designadores que comparten raíz pero cuyo resto (a partir de la raíz común) lleva un dígito en cualquiera de los dos lados sólo cuentan como coincidencia si son idénticos. `BASICO`/`básica` (sin dígito en el resto) sigue matcheando por prefijo; `EDEL-K3`/`EDEL-K2` (dígito en el resto) ya no. Tests nuevos: `board_heading_test.rb` (par positivo/negativo) y `ambiguous_model_responder_test.rb` (una sola hermana recuperada + pregunta nombrando la otra ⇒ menú, 0 llamadas al generador). Los 36 casos de la tabla de verdad y el resto de `board_heading_test.rb` quedan intactos, sin editar ninguna aserción. Verificado: `bin/rails test` 1990 runs / 0 failures; `bin/rubocop` limpio (453 files). | Ninguno. Sólo toca `app/services/rag/board_heading.rb` y sus dos tests; ninguna fase posterior depende de `word_match?`'s comportamiento interno. |
| I-03 | 0b | Sonnet | La redacción de la Fase 0b ("cuando un token de la etiqueta y uno de la pregunta comparten raíz pero difieren en sufijo, exija match exacto") es más amplia que lo implementado y, tomada literalmente, es autocontradictoria con el propio requisito de no editar ninguna aserción de `board_heading_test.rb`: `BASICO`/`básica` también "comparten raíz y difieren en sufijo" (`BASIC-O` vs `BASIC-A`). Probado en vivo: quitar la condición de dígito de `sibling_conflict?` (dejar sólo `common_prefix_length >= MIN_COMMON_PREFIX`) rompe 3 tests — `board_heading_test.rb` ("gender and plural variants…") y dos en `structured_evidence_route_test.rb:747,788` (`arca-basico`), porque `StructuredEvidenceRoute`'s comparative-selection pass reutiliza `BoardHeading.board_tokens`/`mentioned?`. El daño se revirtió y el archivo quedó byte-idéntico al commit `72fc7ee`. La implementación cerrada acota el rechazo a sufijos con dígito, que es lo único que distingue una placa hermana (`EDEL-K3`/`K2`) de una variante de género/plural (`BASICO`/`BASICA`). | Fase 1+: si alguna fase futura toca `sibling_conflict?` para "completar" la regla al pie de la letra del texto original, debe releer esta entrada antes — reintroduce la regresión medida arriba. |
| I-04 | 1 | Sonnet 5 | `ContractualLimits::MANUAL[:max_opus_page_fraction]` (citado en el plan como el knob de presupuesto de esta fase) **no es ese knob**: `test/services/contractual_limits_test.rb:75-78` lo fija en `1.0` como el peor-caso de facturación de Gate 9 (`Gate9CostMatrix#max_manual_cost`), y bajarlo rompería esa garantía sin relación con el triaje visual. Se introdujo `DocumentClassProfile::DEFAULT_MAX_OPUS_PAGE_FRACTION = 0.15` como el presupuesto propio y ajeno de esta feature (tomado del "target histórico <15%" que el propio comentario de `ContractualLimits` documenta), consumido únicamente por `FileMultimodalRouter` detrás del flag. `ContractualLimits::MANUAL[:max_opus_page_fraction]` queda intacto en `1.0`. | Ninguno directo. Si un futuro E3a decide unificar ambos knobs, es una decisión explícita a tomar entonces, no algo que esta fase implique. |
| I-05 | 1 | Sonnet 5 | El segundo disparador del router (`route_page`) necesita saber si una página tiene polilíneas largas y varias imágenes pequeñas — dato que formalmente entrega `PdfLayoutExtractor` (Fase 2), que aún no existía al cerrar esta fase. Esto contradice el mapa de dependencias del plan ("Fase 1: independiente de 2/3"). Se implementó un probe privado, no contractual (`FileMultimodalRouter#geometry_signal` + clase privada `SegmentCollector`, mismo patrón del Apéndice B) directamente en `file_multimodal_router.rb`, sin tocar `page_image_density_analyzer.rb` (evitando así el conflicto de archivo que el plan anticipa con la Fase 2, confirmado en curso: `page_image_density_analyzer.rb` apareció modificado por otra sesión durante esta ejecución). Umbrales fijados del propio censo del Apéndice C, no a ojo: `LONG_SEGMENT_MIN_COUNT = 10`, `SMALL_IMAGE_MIN_COUNT = 3`, `LONG_SEGMENT_MIN_LENGTH_PT = 20` (igual al corte de ruido que Fase 2 documenta para `lines`). El umbral de "imagen pequeña" (`SMALL_IMAGE_MAX_AREA_PX2 = 50_000`) **no** está fijado en ningún lado del plan — es una estimación propia basada en el hueco de tamaño observado en los ejemplos del Apéndice B (componentes ≤~19k px² vs fotos de placa ≥~1.3M px²). | Fase 2: al existir `PdfLayoutExtractor.extract`, decidir si conviene refactorizar `FileMultimodalRouter` para consumirlo en vez de este probe duplicado (deduplicación cosmética, no bloqueante) y, si se hace, fijar `size_class` con criterio autoritativo en vez del umbral estimado aquí. |
| I-06 | 1 | Sonnet 5 | Entregable numérico corrido contra el PDF real completo (no una muestra): con los umbrales de I-05, **98/98 páginas (100 %) califican para Opus antes de aplicar presupuesto** — 19 `scanned_dense` (portada + las 18 divisoras del Apéndice E, sin excepción) + 79 candidatas geométricas (el resto exacto del documento). Cifra consistente con la del Apéndice C (80/98 vía muestreo) y con la página 3 del Apéndice D (73 segmentos largos medidos, idéntico al valor verificado ahí). Con `DocumentClassProfile::DEFAULT_MAX_OPUS_PAGE_FRACTION = 0.15` el resultado real es **33.7 %** de páginas en Opus, no 15 % — el presupuesto se aplica sólo sobre el disparador geométrico y se suma al 19.4 % ya incondicional de `scanned_dense`. Tabla completa, ranking por complejidad y proyección de coste (Sonnet $3/$15, Opus $5/$25 por MTok; ~2,250 tokens de entrada/página por bloque `document`, 8,000 de salida) en `docs/rag/triaje_visual_medicion.md`. **No se invocó Haiku en vivo** con el schema v2 (costo real, no autorizado sin pedirlo) — no cambia el resultado de tier para este documento porque el disparador geométrico por sí solo ya cubre el 100 % de las páginas de contenido (el OR con `visual_complexity: high` no tiene nada que agregar aquí), pero significa que `DocumentClassProfile.classify` nunca corrió con datos reales de Haiku para SEGURIDADES. | Fase 5/Gate B: no asumir que existe una clasificación de documento (`DocumentClassProfile.classify`) medida para SEGURIDADES — no corrió. Decisión humana pendiente #3 del plan: la fracción de producción, con esta tabla en mano. |
| I-07 | 2 | Sonnet 5 | El `bbox` de `images:` no salió de "~6 líneas" dentro del recorrido de `Resources` existente, como estimaba el plan: ese recorrido es puramente sobre el diccionario de recursos (sin content stream) y no tiene forma de saber dónde se pintó cada XObject. Se agregó un segundo pase de content-stream (`PageImageDensityAnalyzer::ImagePlacementCollector`, processor privado que trackea el CTM vigente en cada operador `Do`) que alimenta el mismo bucle de `compute_image_area`; ese método pasa de devolver `[total_area, has_images]` a `[total_area, has_images, images]`. Un XObject declarado en `Resources` pero nunca pintado (`Do`) recibe `bbox: nil` en vez de romper — cubierto por test. `has_images`/`text_layer_chars`/`image_area_ratio` no cambian de valor ni de fuente; `PageRelevanceFilter` y `FileMultimodalRouter` siguen viendo exactamente las mismas claves que antes. | Fase 3/5: al consumir `images[].bbox`, tratar `nil` como "sin posición conocida" — no debería ocurrir en páginas reales bien formadas (todo XObject declarado en un PDF exportado se pinta), pero la guarda existe y el contrato lo permite. |
| I-08 | 2 | Sonnet 5 | `words` agrupa por adyacencia visual — glifos en la misma línea (baseline `y` dentro de una tolerancia) fusionados si el hueco horizontal entre ellos es pequeño relativo a la altura del glifo — y no por operador `Tj`/`TJ` ni por separación en espacios. Verificado en el fixture: `CONECTOR AI` (una sola etiqueta impresa con espacio interno) queda en una única entrada de `words`, mientras que `CONECTOR AI` y `CONECTOR AG` en la misma fila, con hueco grande entre ellas, quedan separadas — exactamente el ejemplo del contrato de datos. La Fase 3, al resolver el extremo de una arista, debe comparar contra `words[].text` tal como sale de este agrupamiento (puede incluir espacios internos; no asumir tokens de una sola palabra). Por separado: la Fase 1 (I-05) implementó su propio probe geométrico privado (`FileMultimodalRouter#geometry_signal` + `SegmentCollector`) porque `PdfLayoutExtractor` no existía todavía, y dejó registrado como hallazgo propio decidir si conviene refactorizarlo para consumir este contrato ahora que existe. Esta fase no toca `file_multimodal_router.rb` — es archivo de la Fase 1, fuera de alcance ("sólo tu fase") — así que esa deduplicación queda pendiente y sin dueño. | Fase 3: usar `words[].text` verbatim (con espacios) al resolver etiquetas, no tokens partidos. Sin dueño: alguien debe decidir si refactorizar `FileMultimodalRouter#geometry_signal` para usar `PdfLayoutExtractor` en vez de su probe duplicado (I-05), y si lo hace, fijar `size_class` ahí con el criterio autoritativo de `PageImageDensityAnalyzer::SMALL_IMAGE_MAX_AREA_PX2` en vez del umbral estimado por separado en I-05. |
| I-09 | 3 | Opus 5 | **La geometría real no es la que el plan supone, y por eso las cuatro guardas escritas no bastaban.** Medido con el extractor de la Fase 2 sobre `SEGURIDADES 1.1-1.pdf`: (a) las líneas guía de la página 3 son en su mayoría **bucles** — el cable sale de un terminal de `CONECTOR AI`, baja, pasa por la foto del componente y **vuelve a otro terminal del mismo conector**; los dos extremos resuelven a la misma etiqueta y no se emite nada, que es lo correcto, porque el componente está en el *medio* de la cadena y ningún extremo lo nombra; (b) el extremo del lado del componente **no cae sobre la etiqueta sino sobre la foto**, y la etiqueta está al lado (18.8 pt en `LIMITADOR` p.3, 22.8 pt en `ALUMBRADO CABINA` p.63); (c) el extremo del lado del conector **queda oculto detrás del gráfico de la regleta** (la Fase 2 ve el punto real, no el visible) y a veces fuera del rótulo impreso (23.7 pt en el borne 1 de `CONECTOR AI`). De ahí `TERMINAL_TOLERANCE_PT = 25.0`, medido, no elegido; lo que hace segura esa holgura no es la distancia sino la unicidad: dos etiquetas en rango ⇒ nada. Guardas añadidas sobre las cuatro del plan, cada una con contraejemplo medido: **unión T** (un extremo que toca el interior de otro segmento no es un final — es lo que elimina las reglas de tabla, cuyos extremos tocan la caja exterior a 0.75 pt en la página 3), **etiqueta que la cadena pasa por encima** (página 32: un cable de `CN7` a `OBSTACULO` termina a 14 pt de `FOTOCELULA` pero corre 5.2 pt **por debajo** de ese texto ⇒ el texto rotula el recorrido, no el final), y **texto que no es un nombre** (fila de números de borne `4  5  6  7…` p.93, fila de conectores fusionada `C1 C 2  C3…` p.95, anotación `(NO)` p.14, que la página imprime tres veces junto a tres aparatos distintos). También hubo que **fusionar palabras apiladas** para obtener el verbatim del Apéndice D (`STOP FOSO`, `BOTO. REVISION`): la Fase 2 entrega una entrada de `words` por línea de texto (I-08), y la fusión se bloquea si hay una **regla dibujada** entre las dos (sin eso, las filas de tabla de la página 17, a 3.2 pt, se fusionan en `PS2V… PS2VH ….`). **Rendimiento medido sobre las 98 páginas: 23 aristas en 22 páginas; 76 páginas devuelven `[]`.** Revisión a mano con visión de las 9 aristas que caen en 8 páginas (3, 11, 12, 14, 52, 63, 93, 95) contra la página renderizada: **0 incorrectas**; páginas 17 y 32 revisadas y su `[]` es correcto (en la 17 la regleta es un ráster, así que sus números no son texto impreso y ningún extremo puede resolver). El caso `ACUÑAMIENTO` del Apéndice D resuelve a **(c) ninguna arista** por evidencia: ningún extremo de cadena cae dentro de la tolerancia; la única línea cercana la pasa a 6.4 pt. | **Gate A:** el número de cobertura ya está (22/98 páginas), pero la tasa contra lectura humana sigue pendiente y va a salir baja en *recall* — el objetivo del gate (≥85 % correctas, 0 incorrectas) es de **precisión** y se cumple en la muestra revisada. **Fase 4:** presupuestar ~1 arista por página, no 12; el desborde de chunk por tope de 12 aristas **no se va a activar en este documento**. **Fase 5 / Gate B:** T1 como verdad-terreno gratis para calibrar T2 sólo existe en 22 páginas, no en 80 — y en la página 3 el propio T1 deja 11 de las 13 relaciones humanas sin derivar. El anclaje foto→etiqueta que describe la matriz de capacidades (`images[].bbox` + etiqueta adyacente) **no está implementado** y es la palanca más grande sobre la cobertura de T1: los bucles y los extremos sobre foto se resolverían con él. Queda fuera de la Fase 3 a propósito (el plan pide resolver *la etiqueta del extremo*, y sólo `leader_line`). |
| I-10 | 3 | Opus 5 | El corte de ruido de la Fase 2 (`LINE_NOISE_MAX_MANHATTAN_PT = 20`, documentado como "ruido de bordes y subrayados finos") **corta cadenas legítimas**: los codos cortos de una polilínea caen por debajo del umbral y desaparecen. Medido en la página 3: el cable magenta que une `FINALES` con `CONECTOR AI` pasa por un codo de 14.2 pt de longitud Manhattan que `build_lines` descarta, y la polilínea llega al derivador partida en dos trozos inconexos (uno de 1 segmento y otro de 5). El de 1 segmento resuelve y produce la arista correcta; el de 5 se rechaza por longitud. Es decir: **una arista de las dos de la página 3 se salvó por casualidad**. No se toca `pdf_layout_extractor.rb` — es archivo de la Fase 2, fuera de alcance. | Gate A: al contar páginas sin cobertura T1, distinguir "sin evidencia" de "cadena partida por el corte de ruido". Si alguien quiere subir la cobertura de T1 sin tocar el diseño, bajar ese umbral (o emitir los segmentos cortos con una marca) es probablemente el cambio más barato — pero es una edición al contrato de la Fase 2 y necesita su propia medición de falsos positivos. |
| I-11 | 3 | Opus 5 | **El derivador no afirma dirección, y el contrato del plan sí la afirmaba.** No hay nada en la geometría que diga cuál extremo es el componente y cuál el conector. Se probaron y descartaron dos reglas: por *hub* (la etiqueta con ≥2 terminales de cadena) da la dirección **al revés** en la página 63, donde tres cables convergen en la lámpara `ALUMBRADO CABINA` y sólo uno resuelve al conector `J12`; por *corchete* (rótulo encerrado en un recuadro dibujado) no es detectable — el pill de `J12` no deja ni rects ni segmentos en el contrato de la Fase 2. La implementación ordena el par **geométricamente** (extremo más abajo en la página primero, desempate por x), sólo para que la salida y el `RECORD_ID` de la Fase 4 sean estables; en las tres aristas verificadas a mano ese orden coincide con componente→conector, pero es una convención de maquetación de este documento, no una inferencia. En consecuencia `evidence` dice `… une X (bbox) con Y (bbox)` en vez de "termina en el corchete rotulado …": no se detectan corchetes y no se debe escribir que se detectaron. | **Fase 4:** `ACTION: A -> B` sigue siendo la gramática correcta (es lo que matchea `CONNECTION_CLAIM_PATTERN` y nombra ambos extremos en un mismo fragmento), pero el párrafo de reglas **no debe presentar la flecha como dirección** ni la respuesta debe parafrasearla como "A alimenta a B". Si la Fase 5 (visión) sí puede decir cuál extremo es el conector, ahí se gana la dirección — no aquí. |
| I-12 | 3 | Opus 5 | El test de la Fase 2 "nada en producción invoca el extractor" (`pdf_layout_extractor_test.rb:85-95`) hace grep sobre el **texto crudo** del archivo, comentarios incluidos, así que cualquier fase posterior que **documente** el contrato en un comentario (`# … PdfLayoutExtractor.extract …`) lo rompe. Ocurrió en vivo al escribir esta fase. Se resolvió redactando el comentario propio para no matchear; **no se tocó el test de la Fase 2** (archivo de otra fase). El test equivalente de esta fase sí ignora las líneas de comentario. | Cualquier fase futura que mencione `PdfLayoutExtractor.extract` o `.new` en un comentario dentro de `app/**/*.rb` verá fallar ese test sin haber invocado nada. Arreglo de una línea (saltar líneas que empiezan por `#`), sin dueño asignado. |
| I-13 | Gate A | Opus 5 | **`PdfLayoutExtractor` rompe el texto rotado 90°, y eso produce citas falsas.** Los rótulos verticales de borne llegan a `words` **glifo a glifo**, con `bbox` invertido (`x0 > x1`) o de altura cero, y el agrupamiento por `y` descendente **invierte el orden de lectura**. Medido en la página 61, regleta `JC3`: el borne impreso `P35B` sale como cuatro entradas `"P"`,`"3"`,`"5"`,`"B"`, todas con `bbox [790.3, …, 781.3, …]`; el derivador se queda con `"B"` y emite `CERRADURAS EXTERIORES -> B`, un nombre que no está impreso en ninguna parte. Página 67, misma raíz y otro síntoma: el borne 2 de `P3` está rotulado **`ES`** y se emite `PUERTAS EXTE. -> SE`, escrito al revés. Bajo la Fase 4 eso se renderiza como `ACTION:` y bajo la 6b la respuesta queda autorizada a reproducirlo verbatim. Hay un tercer síntoma sin relación con la rotación pero de la misma familia (agrupamiento de glifos): el divisor de la página 8 imprime `CARLOS SILVA` con espacio —verificado con visión— y el extractor devuelve `CARLOSSILVA`, porque `SILVA` cambia de tipografía a mitad del rótulo. **No se tocó `pdf_layout_extractor.rb`: es archivo de la Fase 2 y el Gate A no implementa.** | **Bloquea la Fase 4** junto con I-14. **Fase 2:** hay que decidir la política —emitir el texto rotado como una sola entrada con su orden de lectura correcto, o marcarlo y que la Fase 3 lo descarte—; cualquiera de las dos cierra el defecto, la segunda es más barata y más segura. **Fase 8:** el verbatim bueno del divisor 8 es `CARLOS SILVA`, no lo que devuelve el extractor hoy. |
| I-14 | Gate A | Opus 5 | **La guarda de unicidad de `TopologyEdgeDeriver` es ciega ante bornes rasterizados, y ahí produce aristas que no están dibujadas.** El comentario de `TERMINAL_TOLERANCE_PT = 25` dice, correctamente, que lo que hace segura esa holgura no es la distancia sino la unicidad. Pero **la unicidad sólo funciona si las etiquetas rivales están en la capa de texto**, y en este documento la numeración de bornes suele estar dentro de la foto de la regleta. Dos falsos positivos medidos. **Página 56 (MP–MICROBASIC):** el cable magenta va del borne `+24` de `CC1` al conector `CC2` —es un puente conector→conector—; los rótulos `109 111 … 120 +24 A B C D` **no existen en `words`**, así que el único texto a ≤25 pt del extremo es `PISO SUPERIOR`, 22,9 pt más abajo y perteneciente a **otro cable** (el rojo del borne 120 al display "10"); se emite `PISO SUPERIOR -> CC2`, una conexión que no está dibujada. **Página 97 (THYSSEN–CMC 4):** el cable va del borne `C1` de `CN32` a `PUERTAS FRONTALES`; `C1`/`C2` son ráster y el texto más cercano es `PESTLLOS TECHO CABINA`, a 14,1 pt y de otro grupo del dibujo arriba a la derecha; se emite `PUERTAS FRONTALES -> PESTLLOS TECHO CABINA`, dos dispositivos reales que ningún cable une. Reserva aparte, no contada como incorrecta: **página 64**, `LIMITADOR CONTRAPESO -> J22` sale de un conductor que **atraviesa `LIMITADOR CABINA`**; el par comparte conductor y la afirmación es cierta, pero se pierde el dispositivo intermedio, que es justo el dato que importa con la serie abierta. | **Bloquea la Fase 4** junto con I-13. **Fase 3:** la guarda necesita una señal de "aquí hay un competidor que no puedo leer" —p. ej. rechazar cuando el extremo cae dentro del `bbox` de una imagen y la etiqueta candidata está fuera de ella; `images[].bbox` ya existe en el contrato de la Fase 2 desde I-07 y no se está usando. **Fase 6a:** el endurecimiento de `AnswerSafetyProcessor` no salva esto — la línea `ACTION:` estará en la evidencia, así que el guard la dará por soportada. La procedencia `leader_line` es tan fuerte como esta guarda. |
| I-15 | Gate A | Opus 5 | **Los bucles no son el mecanismo dominante del silencio de T1; I-09 se equivocó en el porqué, no en el qué.** I-09 escribió que las líneas guía "son en su mayoría bucles … ambos extremos resuelven a la misma etiqueta y no se emite nada". Medido sobre las 98 páginas, la guarda `same_label_loop` **se dispara exactamente 1 vez** (página 98). Los bucles **no llegan** a esa guarda: mueren antes en `MAX_CHAIN_SEGMENTS` o en la guarda de bifurcación. Embudo completo medido: 18 156 extremos de segmento → **9 706 (53,5 %) en nudos de 3+**, 5 164 en codos, 3 286 libres → 2 652 recorren cadena válida (468 mueren por `>4 segmentos`, 166 por bifurcación) → **1 326 cadenas** → rechazos: **unión T 639 (48,2 %)**, **extremo sin etiqueta impresa a ≤25 pt 563 (42,5 %)**, pasa junto a la etiqueta 46, dos etiquetas en rango 39, no es un nombre 13, **bucle 1** → 25 emitidas → **23 tras deduplicar**. En la página 3, de 28 extremos libres, 12 mueren por `>4 segmentos` y ninguno por bucle. La conclusión práctica de I-09 (los bucles no producen aristas, y eso es correcto) se sostiene. | **Fase 5:** el motivo dominante real —42,5 % de los rechazos, dominante en 32 páginas— es que **la numeración de bornes está dentro del ráster de la regleta**. Contraejemplo canónico: la página 17 (CTA–SR8P) tiene ~15 relaciones con número de borne explícito y T1 emite `[]` porque `32 78 77 76 185 184…` son píxeles. Eso es exactamente lo que T2 sí puede leer, y es la mayor palanca de cobertura del plan. |
| I-16 | Gate A | Opus 5 | **Bajar el corte de ruido de la Fase 2 empeora la cobertura: el remedio propuesto en I-10 está medido y es contraproducente.** I-10 sugirió bajar `LINE_NOISE_MAX_MANHATTAN_PT` como "probablemente el cambio más barato" para subir el recall de T1. Barrido sobre las 98 páginas: con el corte actual de 20 pt, **23 aristas / 22 páginas**; con corte de 2 pt, **21 aristas / 21 páginas**, y en la página 3 **desaparece `FINALES ↔ CONECTOR AI`**. El mecanismo que I-10 describió es correcto —esa arista se salvó porque el corte partió la polilínea y el trozo de 1 segmento resolvió—; al reunir la polilínea entera la cadena vuelve a chocar con la bifurcación y el tope de longitud. Segundo barrido, sobre `MAX_CHAIN_SEGMENTS`: de 4 a 6 gana **una** arista en todo el documento (23→24) y de 6 a 12 no gana ninguna; en la página 3 ni con tope 40 aparece una tercera arista. **Ninguna de las dos constantes es el cuello de botella.** El techo es estructural: el documento dibuja series y bucles, no líneas guía punto a punto, y el otro extremo suele ser un ráster. | **Fase 2 / Fase 3:** no gastar trabajo en calibrar estas dos constantes; está medido que no compran cobertura. La palanca real es el anclaje `images[].bbox` → etiqueta adyacente que I-09 dejó sin dueño, y para el 42,5 % de rechazos del lado del conector, T2. |
| I-17 | Gate A | Opus 5 | **`section_path` tiene 2 niveles, no 3.** El plan describe "el `section_path` de 3 niveles derivado de las 12 divisoras" y ejemplifica con `ALJO` / `CONTROL LEVEL 1B` / `ALTIUS`. Extraída la página 2: `ALJO` en y=517,9 (marca, centrada, cuerpo grande) y dos viñetas `- CONTROL LEVEL 1B` (y=389,4) y `- ALTIUS` (y=324,6). **Son hermanos, no padre e hijo**: son dos modelos de ALJO, y las páginas 3-6 son de `CONTROL LEVEL 1B` mientras la 7 es de `ALTIUS`. El divisor entrega **marca + lista plana de modelos**; el segundo nivel de una página de contenido sale de emparejar su título con una viñeta de su divisor. Forma correcta: `section_path = [MARCA, MODELO]`, con `section_identity == section_path.first` intacto. Extracción verificada en las **18** divisoras (no 12: ver la corrección del Apéndice C) y contrastada 18/18 contra el Apéndice E, más los 98 títulos de página. Dos discrepancias de verbatim, ninguna de la tabla: `CARLOSSILVA` es defecto del extractor (I-13, la página imprime `CARLOS SILVA`) y `HATS_-_ASOCIADOS` lleva los guiones bajos **en el PDF** — el Apéndice E los normalizó. | **Fase 4:** implementar 2 niveles, no 3; el invariante de retrocompatibilidad no cambia. **Fase 8:** las páginas 46 y 76-79 caen en secciones (`FAIN`, `RECOBA`) cuyo título nombra **otra marca** (`RECOBA` monta placa FAIN). Es fiel al PDF; no tratarlo como error de ingesta. |
| I-18 | Gate A | Opus 5 | **`ACUÑAMIENTO` resuelve a (c) ninguna arista por evidencia, y la lectura humana del Apéndice D es incorrecta.** Medido: la etiqueta ocupa `bbox [573.9, 117.5, 633.0, 124.8]` y el extremo de segmento **más cercano está a 28,1 pt** (en `(638.2, 152.9)`), fuera de `TERMINAL_TOLERANCE_PT = 25`. La proximidad en `x` nunca se consulta. Verificado además que la abstención **no depende del tope de cadena**: con `MAX_CHAIN_SEGMENTS` en 4, 8, 16 y 40 la página 3 emite siempre las mismas dos aristas. Verdad-terreno visual leída de la lámina: `ACUÑAMIENTO` está **sólo en AG** — el cable verde sale del borne 8 de AG, entra en `ACUÑAMIENTO`, sigue a `AFLOJACABLES`, sigue a `BOTO. REVISION` y vuelve al borne 7. El Apéndice D lo puso en **ambas** listas (13 menciones para 12 etiquetas) y eso es un error humano, ya corregido en el sitio. Verdad-terreno buena: **7 en AI, 5 en AG, 12 relaciones, 12 etiquetas, ninguna repetida**. Nota honesta: aquí la proximidad en `x` habría acertado por casualidad; eso no la valida — no hay forma de saber cuándo miente, y la abstención sigue siendo la conducta correcta. | **Fase 3:** el caso fixture #1 sigue verde y su aserción es correcta. **Fase 8:** usar la tabla corregida del Apéndice D, no la original. |
| I-19 | 2b | Sonnet 5 | **I-13 cerrado: la causa raíz es geométrica y direction-agnostic, no "x0 > x1 o altura cero" literal.** Derivado del propio `decode_horizontal_text` de HexaPDF (`ctm.premultiply(tm)` por glifo): una rotación de 90° en cualquier sentido intercambia los dos ejes del glifo exactamente — el borde "ancho" (`lower_left→lower_right`) deja de ser horizontal y el borde "alto" (`lower_left→upper_left`) deja de ser vertical. Medido con fixture propio (no se tuvo acceso al PDF real de producción): en un sentido de rotación el bbox agregado sale con `x0 > x1` (el síntoma citado en el plan); en el sentido contrario sale con `y0 > y1` (altura invertida, no exactamente "cero" pero sí inválida) — los dos son la misma causa vista desde ejes distintos. Implementado: `rotated_glyph?` comprueba los dos bordes del glifo contra `GLYPH_AXIS_TOLERANCE_PT = 1.0`, sin depender de qué eje salió invertido; detecta ambos sentidos con la misma prueba. Efecto de segundo orden, más general de lo pedido: `word_entry` pasó de calcular el bbox con sólo dos esquinas (`lower_left` min / `upper_right` max, válido sólo si el glifo es axis-aligned) a las **cuatro** esquinas de cada glifo, así que ninguna entrada —rotada o no— puede salir con bbox inválido; para glifos no rotados el resultado es matemáticamente idéntico al cálculo anterior (verificado: los 9 tests previos de la Fase 2 pasan sin cambiar una sola aserción). Cerrado de paso, mismo método: el hueco perdido en `CARLOS`→`SILVA` (divisor p.8) no era por la rotación, sino porque `word_gap_tolerance` sólo miraba la altura del glifo **anterior**; si el rótulo cambia a una tipografía/tamaño menor a mitad, la tolerancia calculada con el glifo grande "traga" el hueco real entre palabras (no hay glifo de espacio explícito en ese layout). Fix: la tolerancia usa la altura **menor** de los dos glifos adyacentes. Verificado con fixture (`CARLOS`/`SILVA` a tamaño 14/6pt, hueco de 6.5pt: antes fusionaba en `CARLOSSILVA`, ahora emite dos entradas separadas). **No se tocó `LINE_NOISE_MAX_MANHATTAN_PT`** (I-16). Fixture nuevo: `test/fixtures/files/pdf_layout_extractor_rotated_sample.pdf` (no se modificó el fixture de la Fase 2, que sigue intacto). Suite + rubocop verdes: 2061 runs / 0 failures (2056 + 5 tests nuevos); 469 files, 0 offenses. | **Bloquea la Fase 4 junto con I-14** hasta que 3b cierre — I-13 solo, por diseño, no autoriza nada. **Fase 3b (siguiente):** `rotated:` es una clave que sólo aparece (con valor `true`) en la entrada de `words` que la produjo; su ausencia significa "no rotada" — no comprobar `== false`. El `text` de una entrada rotada **no está en orden de lectura** (síntoma original de I-13, decisión de no rescatarlo se mantiene): la guarda de 3b debe descartarla como candidata a extremo de arista por la clave, no intentar leer o normalizar su texto. **Fase 8:** el verbatim bueno de un rótulo con cambio de tipografía interno (`CARLOS SILVA`) ya no requiere reconstrucción manual — sale como dos entradas de `words` adyacentes en la misma línea; quien lo lea debe unirlas con espacio si reconstruye el título, no concatenarlas directo. |
| I-20 | 3b | Opus 5 | **I-14 cerrado, pero la guarda que el plan redactó, tomada al pie de la letra, mata dos aristas correctas: la frontera hubo que medirla.** El plan pedía rechazar cuando "el extremo cae dentro del `bbox` de una imagen y la etiqueta candidata cae fuera de esa imagen". Medido sobre las seis páginas en juego, esa regla literal rechaza **todo**: cada página de este documento lleva **dos imágenes de fondo a página completa** (`[0,0,960,540]`), así que todo extremo cae dentro de una imagen, y en las dos aristas correctas más expuestas la etiqueta cae **fuera** del gráfico que rotula (pág. 63, `J12` a 16,03 pt de la regleta que nombra; pág. 3, `LIMITADOR` sí solapa su foto, pero `FINALES` y `CONECTOR AI` sólo están dentro del fondo). Regla implementada, que subsume la del plan y es la que separa los cuatro casos: **el extremo puede ser nombrado sólo por una etiqueta a la que ninguna otra etiqueta impresa con otro nombre esté más cerca de esa misma imagen.** Una etiqueta dentro de la imagen tiene distancia 0 y nadie la supera (caso pág. 3), y las imágenes de fondo quedan inertes porque todas las etiquetas están a 0 de ellas. Distancias medidas, gap Chebyshev caja-a-caja: pág. 3 `LIMITADOR` **0,00** (rival más cercano `POLEA` a 11,37) ✅ · pág. 63 `J12` **16,03** (rival impreso recto más cercano `CERROJOS` a 45,79) ✅ · pág. 56 `PISO SUPERIOR` **18,23** contra `CC1` —el nombre de la propia regleta— a **13,18** ❌ · pág. 97 `PESTLLOS TECHO CABINA` **6,56** contra dos filas de nombres de conector que **solapan** la regleta, a **0,00** ❌. Dos exclusiones del ranking, ambas con contraejemplo medido: (a) **una etiqueta con el mismo texto no es rival** —la pág. 39 imprime `CERROJOS EXTERIORES` dos veces, arriba y abajo de la misma foto, a 1,14 y 4,22 pt; sin esta exclusión la arista correcta `CERROJOS EXTERIORES ↔ HUE_1` muere a manos de su propio nombre, y se comprobó en vivo que muere—; (b) **las etiquetas rotadas no cuentan** como candidatas a rotular la imagen —son la numeración de bornes de la propia regleta, nunca pueden ser extremo, y en la pág. 63 cuatro de ellas están a 1,2-4,0 pt de la regleta que `J12` legítimamente nombra—. **Delta medido sobre las 98 páginas** (`script/gate_a/run.rb`, mismo guion del Gate A): **22 aristas / 21 páginas → 19 aristas / 18 páginas**; sobreviven **las 19 correctas del Gate A, todas**; **0 aristas nuevas**; embudo: `raster_rival` 4 rechazos, `rotated_label` 1, el resto de las etapas idéntico (1 326 cadenas, `t_junction` 639, `no_label_at_terminal` 562). **No se tocaron** `TERMINAL_TOLERANCE_PT`, `LINE_NOISE_MAX_MANHATTAN_PT` ni `MAX_CHAIN_SEGMENTS` (I-09, I-16). | **Gate A-bis:** el punto de partida son **19 aristas en 18 páginas**, no 23 en 22; hay que revisarlas todas con visión. La muestra de 11 páginas sigue valiendo: en ella T1 emite ahora 7 aristas, las 7 correctas del Gate A, con las 4 falsas en `[]`. **Fase 5:** `images[].bbox` ya tiene su primer consumidor y la relación "imagen ↔ etiqueta que la rotula" está implementada como *ranking de cercanía*, no como anclaje; el anclaje foto→etiqueta que I-09 dejó sin dueño puede reutilizar `outranked_on_an_image?` en vez de reinventarlo. **Fase 4:** la salida no cambia de forma; sigue siendo ~0,2 aristas por página. |
| I-21 | 3b | Opus 5 | **"4 aristas falsas" era la cuenta del Gate A; al empezar 3b ya eran 3, y una había cambiado de nombre.** Medido con el extractor de 2b ya mergeado y el derivador sin tocar: **pág. 67 ya devolvía `[]`** —el `PUERTAS EXTE. -> SE` del Gate A desapareció con el bbox corregido de 2b, y no por una guarda de nombre sino porque, con la caja bien puesta, el cable **pasa por encima** de `SE` y salta la guarda de "la cadena pasa junto a la etiqueta"; es una abstención correcta obtenida por un camino incidental— y **pág. 61 mutó**: de `CERRADURAS EXTERIORES -> B` (Gate A) a `TENSORA -> A 8 2 P`, el borne vertical `P28A` leído al revés. Es decir, 2b arregló el bbox pero **no** el defecto de citar texto rotado: sólo cambió qué basura se citaba. Eso confirma la decisión de I-13/2b de descartar y no rescatar, y confirma que la guarda de rotación de 3b era necesaria y no redundante. Efecto colateral registrado: en la pág. 98 la única cadena que el Gate A rechazaba por `same_label_loop` ahora muere una guarda antes, por `raster_rival` — mismo resultado, motivo distinto, y por eso el contador de bucles del embudo pasa de 1 a 0. | **Gate A-bis:** la tabla de 23 aristas de `gate_a_medicion_topologia.md` §2 y el embudo de §3.1 están **obsoletos** y hay que reescribirlos en el sitio, no compararse contra ellos. El antes/después publicable es 23 (Gate A) → 22 (tras 2b) → **19 (tras 3b)**. |
| I-22 | 3b | Opus 5 | **Tres decisiones de implementación de la guarda de rotación que no estaban en el plan y que hay que conocer antes de tocar este archivo.** (a) **Una palabra rotada no se apila con una recta.** `group_stacked` fusiona palabras verticalmente contiguas para reconstruir rótulos de dos líneas (`STOP` / `FOSO`); sin separar por rotación, un borne vertical pegado bajo un rótulo recto lo contamina con su texto **y con su marca `rotated`**, y la etiqueta correcta se pierde por la guarda nueva. Con la separación, el recuento total de etiquetas del documento sube de 3 229 a 3 233 y ninguna arista cambia. (b) **Una etiqueta rotada no se elimina del conjunto, se rechaza al final.** Igual que las "no-nombre" de I-09: quitarlas antes convertiría un "dos etiquetas en rango ⇒ rechazar" en un acierto limpio. Verificado con test: una etiqueta rotada en rango junto a una buena sigue dando `[]`. (c) **`script/gate_a/run.rb` se actualizó** —el `DiagnosticDeriver` del Gate A duplica a mano la lógica de `sole_label_at` para poder atribuir el motivo de cada rechazo; sin añadirle los dos motivos nuevos, su embudo dejaría de cuadrar con `derive` y el Gate A-bis mediría mal. Es un archivo de otra fase; se tocó **sólo** ese espejo, y es la única edición fuera de la Fase 3b. | **Cualquiera que toque `TopologyEdgeDeriver`:** si cambia el orden de rechazos de `sole_label_at`, tiene que cambiar el mismo orden en `DiagnosticDeriver#label_state`, o el embudo del gate miente. Son dos copias de la misma decisión y no hay test que las ate. |
| I-23 | 3b | Opus 5 | **El Protocolo de traspaso se incumplió dos veces seguidas y casi cuesta el entregable más caro del plan: ni el Gate A ni la Fase 2b commitearon.** Al empezar 3b, el árbol tenía sin commitear el extractor de 2b y su fixture, y **sin trackear** `docs/rag/gate_a_medicion_topologia.md` y `script/gate_a/` — es decir, el informe que contiene las 153 relaciones leídas a mano (la verdad-terreno de la Fase 8, la parte cara e irrepetible del plan) y los guiones que el Gate A-bis tiene que volver a correr vivían sólo en el working tree, a un `git clean` de desaparecer. Por eso las tres celdas de la columna Commit de la tabla de estado estaban vacías pese a decir "cerrada". Resuelto aquí commiteando las tres fases en orden de dependencia y anotando los hashes: **2b `f4ab397`**, **Gate A `f7aa592`**, **3b `1cb789b`**. Commitear sólo 3b no era opción: habría dejado un árbol donde la guarda de rotación no tiene ningún extractor que emita `rotated`. **Sigue pendiente** el housekeeping de `.claude/settings.json` que la Fase 0 dejó abierto (decisión del dueño: no se commitea todavía). | **Toda fase siguiente:** el punto 4 del Protocolo de traspaso ("marca la fase como cerrada y anota el commit") no es burocracia — es lo que hace que el trabajo exista fuera de tu sesión. Comprueba `git status` **antes** de declarar cerrada tu fase, y si encuentras trabajo de una fase anterior sin commitear, regístralo en vez de construir encima en silencio. |
| I-24 | 6a | Opus 5 | **6a no es inerte al desplegarse: el ancla `ACTION:` rechaza también pares correctos que la evidencia documenta en prosa o en fila de tabla.** La instrucción se implementó al pie de la letra (el par de extremos tiene que ser un par de substrings de **una misma línea `ACTION:`**), y eso bloquea el defecto buscado, pero la contrapartida está medida con el procesador ya construido: (a) `"El LIMITADOR se conecta al PARACAIDAS."` con dos `ACTION:` que comparten `CONECTOR AI` ⇒ **rechazado**, que es el objetivo de la fase; (b) `"La FOTOCELULA se conecta a la SERIE PUERTAS."` con evidencia que contiene **esa misma frase verbatim** ⇒ **rechazado**, siendo una respuesta correcta y citada; (c) el par en una fila de tabla (`\| CERROJOS CABINA \| CUADRO DE MANIOBRA \|`) ⇒ **rechazado**. Es una asimetría con la ruta de identificadores, que acepta cualquier `relationship_fragment?` (`ACTION`/`DETAILS`/`EXPECTED_RESULT`, fila con `\|`, o línea con `conect…`) y que quedó intacta a propósito. La relajación de una línea que conserva entera la defensa anti-encadenado es exigir que ambos extremos estén en **una misma línea de relación** en vez de específicamente en una `ACTION:`: el encadenado sigue muerto porque sigue haciendo falta que los dos extremos estén en la **misma** línea, y el control de 6b "las dos etiquetas en líneas separadas" sigue fallando. **No se hizo: no es lo que dice la instrucción de 6a.** Es decisión humana. Medición asociada: ninguna verificación `required`/`optional` de las 5 rúbricas contiene `/conect\|cablead\|->\|→/`, así que **ningún caso puntuado depende de una redacción que este guard pueda degradar**; y el test de calibración carga hoy **52 casos** (12 + 10 + 10 + 10 + 10), no 42 — el 42 del plan es anterior a la rúbrica v4.1. Suite completa 2090 runs / 0 failures, rubocop limpio. | **Fase 6 (preámbulo):** "demostrablemente inerte … delta cero" es cierto de 6b y **falso de 6a** — corregido en el sitio. **Fase 6b:** si se prefiere la variante de "línea de relación", el sitio exacto es `traced_action_lines` (un patrón, un test) y hay que añadir el control positivo de prosa; si se deja como está, la respuesta correcta para un par digit-less no derivado se degrada a `unsupported_connection`, que es fail-closed pero no gratis. **Fase 8:** medir la tasa de `unsupported_connection` antes/después sobre las 98 páginas; es el único sitio del plan donde se puede cuantificar el coste de este endurecimiento. |
| I-25 | 6a | Opus 5 | **Lo que este guard no cubre, para que 6b no lo sobreestime.** (a) **Sólo lee etiquetas en mayúsculas.** Una paráfrasis en minúsculas (`"El limitador se conecta al paracaidas."`) **escapa** — medido. Se probó y descartó hacer el patrón de etiqueta insensible a mayúsculas: cualquier palabra de ≥3 letras pasa a ser candidata a extremo y la prosa normal se degrada en masa. El ancla de mayúsculas es la misma forma léxica que ya usa `COMPONENT_CODE_PATTERN`, y lo que la sostiene es la regla de reproducción **verbatim** del `generation.txt`: **6b no debe debilitarla**, es el único motivo por el que las etiquetas llegan en mayúsculas a la respuesta. (b) **Necesita una etiqueta a cada lado de la relación**; si un lado no tiene ninguna, la línea se deja intacta a propósito (`"No se documenta a qué borne se conecta la fotocelula."` sobrevive, correcto) — no hay cota de distancia, se toma la etiqueta más cercana, porque una cota sería un bypass. (c) **Extra sobre lo pedido:** una afirmación con flecha debe respetar además el orden de la línea `ACTION:`, así que `"CONECTOR AI -> LIMITADOR"` derivado de `ACTION: LIMITADOR -> CONECTOR AI` se rechaza. Eso hace determinista el "never invert one" de 6b en vez de dejarlo sólo en el prompt; **no contradice I-11**: no se afirma que la flecha sea dirección, se exige reproducir el par tal como está escrito. (d) Reafirma I-14: el guard **no salva** una arista falsa que sí está en la evidencia — si la ingesta escribe `ACTION: PUERTAS FRONTALES -> PESTLLOS TECHO CABINA`, la respuesta que la reproduzca queda autorizada. La procedencia `leader_line` sigue siendo tan fuerte como la guarda de la Fase 3b. | **Fase 6b:** el párrafo verbatim se escribe igual, pero el control de inversión ya está cubierto por test en `answer_safety_processor_test.rb` (no hace falta un control negativo nuevo para eso; sí para los otros cuatro). **Fase 8:** un caso de la batería debería cubrir explícitamente la paráfrasis en minúsculas, que es hoy la vía de escape más barata para un encadenado. |
| I-26 | Gate A-bis | Opus 5 | **Gate A-bis SUPERADO: 19 aristas en 18 páginas, 19/19 correctas, 0 incorrectas — verificadas todas con visión, no una muestra.** Re-corridos `script/gate_a/run.rb`, `walk.rb` y `sensitivity.rb` sobre las 98 páginas con 2b (`f4ab397`) y 3b (`1cb789b`) mergeadas: salida idéntica a la que I-20 predijo (19/18), embudo con `raster_rival` 4, `rotated_label` 1, `same_label_loop` 0, y la mitad de arriba del embudo **byte-idéntica** al Gate A (18 156 extremos, 3 286 libres, 1 326 cadenas) — 2b/3b no tocan la formación de cadenas, sólo el nombrado del extremo. En la muestra congelada de 11 páginas T1 emite 7, **7/7 correctas**, y 56/61/67/97 devuelven `[]`; **recall sin moverse: 7/153 = 4,6 %**. Precisión 63,6 % → **100 %**; el precio es cobertura: 22 → 18 páginas y 5 → **7 secciones de 18 sin ninguna arista** (se suman MP y OTIS, cuyas únicas aristas eran las falsas). Sensibilidad re-medida: mismas dos conclusiones de I-16 con las cifras desplazadas (tope de cadena 4→12 compra +1 arista; bajar el corte de ruido a 2 pt **empeora** 19→17). Suite y linter verdes con el código medido: 2090 runs / 0 failures, 469 files / 0 offenses. `docs/rag/gate_a_medicion_topologia.md` reescrito **en el sitio** (§1, §2, §3.1-3.4, §4.1-4.5, §7, §10); §5, §8 y §9 —la verdad-terreno cara— intactos salvo notas. `led.rb` también se re-corrió: 72/26 páginas y variantes de cabecera idénticas, total de filas 426 → **425** (una fila, por el reagrupamiento de 2b); el corte bien-formada/ruido de §6 (272/154) fue un juicio manual del Gate A y **no se rehizo**. | **Fase 8:** la verdad-terreno de §5, §8 y §9 sigue válida palabra por palabra; de §6 sirve el reparto de páginas, pero **el corte 272/154 hay que rehacerlo con criterio propio** si se generan `required` desde ahí. **Fase 4:** desbloqueada por el gate **pero no autorizada** — falta la decisión humana #4, que este gate expone y **no** resuelve. Los dos números para responderla: precisión **100 %**, recall **4,6 %**, 19 aristas en 18/98 páginas, ~15 pares distintos. **Gate B:** el conjunto de calibración T1 sigue siendo ~15 pares; el gate superado no lo agranda. **Fase 5:** T2 es el único motor posible en **61** páginas de contenido (antes 57). |
| I-27 | Gate A-bis | Opus 5 | **El `bbox` de una etiqueta incluye sus espacios finales, que no tienen tinta — y 1 de las 19 aristas se emite sólo por eso.** `merge_into_words` mete los glifos de espacio en la palabra y `word_entry` los abarca en el `bbox`, así que la etiqueta reclama área donde no hay nada impreso. Medido: **615 de 4 306 entradas de `words` (14,3 %) en 80 de 98 páginas** llevan espacios finales, con tramos fantasma de hasta **889 pt** (`MICONIC BX -6200`, divisor p80). Caso que toca la salida: **pág. 12**, `BM2` tiene tinta hasta x=126,9 pero `bbox` hasta x=281,5, y el extremo de la cadena está en x=186,2 — a **59,3 pt** de la tinta, muy fuera de `TERMINAL_TOLERANCE_PT = 25`; sin el tramo fantasma la arista `PUERTAS MANUALES ↔ BM2` **no se emitiría**. La pág. 11 (`B6`, tinta hasta x=55,4, extremo a 24,4 pt) sobrevive sin el fantasma. Las dos aristas son **correctas contra el dibujo** —verificado con visión— así que el veredicto del gate no cambia; lo que cambia es por qué: aquí el tramo fantasma se extiende sobre la propia regleta que la etiqueta rotula, y nada garantiza que la próxima vez apunte al sitio correcto. Es el mismo mecanismo que hizo fallar el Gate A (creer que hay un nombre impreso donde sólo hay papel), en su tercera variante tras I-13 (rotado) e I-14 (ráster). **No se arregló aquí:** es una decisión de la Fase 2 y tocarlo mueve el agrupamiento de las 98 páginas. | **Cualquiera que toque `PdfLayoutExtractor`:** recortar el `bbox` a la tinta (ignorar glifos de espacio al calcular las esquinas, sin cambiar el `text`) es un arreglo de una línea conceptual pero **cambia el conteo de aristas** y exige re-correr el Gate A — no es cosmético. **Fase 3/3b:** el `bbox` inflado alimenta también `outranked_on_an_image?` y la guarda de unicidad, que comparan distancias caja-a-caja. **Fase 4:** el `evidence` de la arista de la pág. 12 cita un `bbox` que no corresponde a la tinta; si el digest publica coordenadas, publica ésas. |
| I-28 | Gate A-bis | Opus 5 | **`CARLOS SILVA` sigue saliendo `CARLOSSILVA`: el arreglo de I-19/2b se validó con un fixture que no reproduce el caso real.** I-19 cambió `word_gap_tolerance` a la altura **menor** de los dos glifos adyacentes y lo verificó con `CARLOS`/`SILVA` a **14 pt y 6 pt**. Medido sobre el PDF real (divisor p8): las dos tipografías tienen **prácticamente la misma altura** (53,60 y 52,76 pt), el hueco real entre `CARLOS` y `SILVA` es **16,08 pt** y la tolerancia aplicada **31,66 pt** — tomar la menor no cambia nada. La causa es `WORD_GAP_RATIO = 0.6`, que a cuerpo 53 pt da 32 pt cuando un espacio impreso a ese tamaño mide ~14-16 pt: **el problema nunca fue el cambio de tamaño, es el ratio**. No afecta a ninguna arista (ningún divisor emite) y **no se arregló aquí**: bajar el ratio mueve el agrupamiento de palabras de las 98 páginas y necesita su propia medición. §5.2 y §9 del informe del Gate A **siguen vigentes tal cual**. | **Fase 8:** el verbatim bueno del divisor p8 sigue siendo `CARLOS SILVA` y **sigue habiendo que corregirlo a mano** — I-19 decía que ya salía como dos entradas de `words`; sobre el PDF real, no. **Fase 2 (si alguien la reabre):** el defecto de I-13 marcado "cerrado de paso" no lo está; es un hallazgo abierto con causa medida. **Toda fase:** un fixture sintético que no reproduce las magnitudes del documento real no cierra un hallazgo medido sobre el documento real. |
| I-29 | Gate A-bis | Opus 5 | **La "serie con intermedio omitido" son 3 de las 19 aristas (16 %), no una: §4.4 del Gate A se quedó corta, y sólo se ve mirando arista por arista.** Además de la pág. 64 (`LIMITADOR CONTRAPESO ↔ J22` atraviesa `LIMITADOR CABINA`, ya registrada), la revisión visual encontró **pág. 14** (`STOP BOTO. CABINA ↔ XP11`: el conductor magenta atraviesa **`BOTONERA REVISION` y `BARANDILLA`**, dos dispositivos) y **pág. 22** (`OBSTACULO ↔ CN-112`: el cable azul atraviesa `FOTOCELULA`). En los tres la guarda "la cadena pasa junto a la etiqueta" no salta porque el conductor entra y sale del **dibujo** del dispositivo, no de su rótulo, que cae a un lado fuera de la holgura de una altura de línea. No son aristas falsas —el conductor es el mismo— pero un técnico que reciba "LIMITADOR CONTRAPESO va a J22" no sabrá que hay otro dispositivo en el mismo lazo, que es justo el dato que importa cuando la serie está abierta. Detectado sólo porque el Gate A-bis dibujó **una arista por imagen** con `zoom.py`; con `overlay.py` (todas las aristas de la página a la vez, en magenta, sobre láminas que trazan cables magenta) no es distinguible. | **Fase 4:** redactar estas aristas sin sugerir que el lazo tiene sólo dos elementos; el contrato ya dice que `from`/`to` **no** son direccionales (I-11), y esto añade que tampoco son **exhaustivos**. Es el 16 % de la salida de T1, no un caso aislado. **Fase 6b:** el párrafo que autoriza citar topología verbatim debería no autorizar a afirmar que la serie es sólo ese par. **Fase 5/Gate B:** ésta es una capacidad donde T2 gana claramente a T1 — leer los tres dispositivos de un lazo es reconocimiento visual, no encadenado de polilíneas. |
| I-30 | 6b | Sonnet 5 | **Fase 6b cerrada: párrafo de `generation.txt` reemplazado y guardia de vision extendida en `answer_safety_processor.rb`, cerrando I-29 al mismo tiempo.** El párrafo dado "verbatim" en la Fase 6 no incorporaba I-29 (registrado después, en Gate A-bis) — se le añadió la frase "A TOPOLOGY_EDGE pair is not a claim that those are the only two components on that run" antes de la cláusula de `DERIVATION: vision`, el resto se cerró tal cual estaba escrito. En el guardia, `traced_pair?` (de 6a) pasó de leer todas las líneas `ACTION:` sueltas del texto a parsear cada bloque `FIELD_RECORD`/`END_FIELD_RECORD` por separado (`RECORD_BLOCK_PATTERN`), para poder leer la `DERIVATION` **de ese mismo registro** — antes el chequeo no distinguía entre un par `leader_line` y uno `vision`. Cuando la `DERIVATION` es `vision`, el par sólo se considera soportado si la línea de la respuesta trae, ella misma, un calificador de imagen (`imagen\|image\|foto\|photo`) **y** uno de confirmación contra el diagrama (`confirm…\|verific…` a ≤120 caracteres de `diagrama\|esquema\|diagram\|schematic`); sin ambos, se rechaza con el mismo mensaje `unsupported_connection` que ya existía. Deliberadamente no se tocó `Rag::FieldRecordParser` (su `KNOWN_LABELS` es del contrato v8 de la Fase 4, todavía bloqueada, y no incluye `DERIVATION`) ni `IDENTIFIER_PATTERN`. Se añadió también un sweep en `seguridades_rubric_calibration_test.rb`: una respuesta de topología conforme (`leader_line` y `vision`, cada una con su calificador) no matchea ningún patrón `penalized` de las 5 baterías de release-gate **ni del holdout congelado** (6 rúbricas en total), leyendo el holdout inline sin promoverlo a una constante de uso general — igual que ya hace el test que verifica su hash. Verificado: `bin/rails test` 2101 runs / 0 failures (2100 antes de esta fase); `bin/rubocop` 469 files / 0 offenses. | **Fase 4:** cuando redacte el `evidence`/digest de una arista, no hace falta repetir la frase de no-exhaustividad ahí — vive en el prompt de generación, no en el dato indexado. **Fase 5:** cuando el motor T2 emita `DERIVATION: vision`, las respuestas que lo citen **deben** llevar el calificador de imagen + confirmación en la misma línea o el guardia las bloquea; el prompt de extracción de T2 no necesita saberlo, pero el prompt de generación (`generation.txt`) ya lo exige. **Fase 7/8:** si `script/fixtures/rag_seguridades_topology_v1.json` (Fase 8) incluye un caso con una arista `vision`, su respuesta esperada debe incluir el calificador o el guardia la degradará antes de llegar a la rúbrica. |
| I-31 | 4 | Sonnet 5 | **Fase 4 cerrada: contrato v8 mergeado con el flag apagado, dos huecos de diseño resueltos por acotación en vez de por suposición.** `TOPOLOGY_EDGE` se añadió a `FIELD_RECORD_TYPES` (necesario para que `render_field_record`/`allowlisted_value` puedan renderizar el registro que Rails construye), pero el airlock en `validate_field_record!` rechaza **cualquier** `field_record` del modelo con `k: "TOPOLOGY_EDGE"`, incondicionalmente — no hace falta comprobar un campo `method`/`derivation` porque el esquema corto del modelo (`k,h,a,r,ev,x,sw,ra,u`) no tiene ese campo: la sola presencia del tipo ya es la señal de forjado. **(a) `section_path` es de un solo nivel — `[section_identity]`.** La forma `[MARCA, MODELO]` que I-17 describe exige emparejar el título visible de cada página de contenido contra una viñeta de su divisor, un matcher que no está en la lista de archivos de esta fase ni en su Definición de terminado (que sólo pide el invariante `section_identity == section_path.first`, sostenido igual con un solo nivel). Diseñar el emparejador queda para quien necesite el segundo nivel; no hay nada que migrar cuando llegue, `section_path` ya es una lista. **(b) `topology_edges` sólo se renderiza en la ruta síncrona.** `SingleFileChunkingService#topology_for_page` deriva `layout`/`edges`/`digest` por página con `page.binary` todavía en memoria, y `ChunkMergerService` los adjunta al primer chunk sobreviviente de esa página; `BatchResultsParserService#topology_field_records` los renderiza en `# FIELD-SAFETY EVIDENCE RECORDS` junto a los del modelo, con tope de 12/chunk y desborde a chunk hermano (`prepare_topology_chunks!`). En `ManualBatchIngestionService` (ruta asíncrona vía Anthropic Batch API), `layout_digest_for(page)` calcula el mismo digest **antes** de que `page.cleanup` libere el binario y lo pasa al prompt — pero las aristas derivadas no se persisten en ningún sitio para cuando `IngestManualBatchResultsJob` parsea el resultado, mucho más tarde y sin binario disponible. Una página de un long-manual subido por chat recibe el beneficio del digest en el contexto del modelo, pero ningún `TOPOLOGY_EDGE` propio en su chunk. `RECORD_ID` se hizo idempotente sobre geometría añadiendo `derivation`/`derivation_evidence` al fingerprint (mismo patrón que el par `stop_trigger`/`stop_action` ya usaba). `Rag::FieldRecordParser` gana `DERIVATION`/`DERIVATION_EVIDENCE` como labels opcionales — I-30 los dejó fuera a propósito porque el contrato v8 todavía estaba bloqueado; `answer_safety_processor.rb` (Fase 6b) no los necesita, porque ya lee `DERIVATION:` con su propia regexp local sobre el texto crudo del chunk, no vía este parser. Verificado: `bin/rails test` 2123 runs / 0 failures (2101 antes de esta fase); `bin/rubocop` 471 files / 0 offenses. | **Fase 5:** al hilar T2, decidir si las aristas `vision` cruzan el mismo límite asíncrono sin dueño que dejó (b) — si T2 corre en la ruta de batch, hereda el mismo hueco y quizás sea el momento de resolverlo con una capa de persistencia keyed por `custom_id`/página. **Fase 7:** el shadow ingest debería decidir explícitamente si corre SEGURIDADES por la ruta síncrona o la asíncrona — sólo la primera hoy escribe `TOPOLOGY_EDGE`. **Quien diseñe el segundo nivel de `section_path`:** el matcher título-de-página↔viñeta-de-divisor no tiene dueño ni test; `section_path` ya acepta una lista de cualquier longitud, así que añadirlo es aditivo. |
| I-32 | 4 | Sonnet 5 | **Dos tests de guarda de las Fases 2/3 ("nada en producción invoca esto todavía") quedaron obsoletos por diseño, no rotos — Fase 4 es exactamente la fase que termina esa invariante.** `pdf_layout_extractor_test.rb` y `topology_edge_deriver_test.rb` afirmaban una lista vacía de llamadores en `app/**/*.rb`; con `single_file_chunking_service.rb` y `manual_batch_ingestion_service.rb` invocando ambas clases detrás de `IngestionLayoutFlag` (apagado por defecto), esa aserción falla siempre, tenga o no la fase razón. Se reescribieron para fijar la lista exacta de los dos llamadores legítimos en vez de una lista vacía, así que cualquier OTRO llamador nuevo sigue fallando el test tan fuerte como antes. Se tocaron archivos de otra fase (2 y 3) porque la Definición de terminado de esa fase decía literalmente "nada de producción invoca el extractor/derivador todavía" — una premisa que esta fase, por diseño, invalida; no es "algo roto que se aprovechó para arreglar en silencio". | **Cualquier fase futura que añada un tercer llamador a `PdfLayoutExtractor`/`TopologyEdgeDeriver`** (p. ej. la Fase 5 para T2, si reutiliza el extractor sobre páginas rasterizadas) debe extender `allowed_callers` en ambos tests, no ignorarlos. |
| I-33 | 4 | Sonnet 5 | **El Protocolo de traspaso se cumplió a medias en la primera pasada de esta fase, y el propio preámbulo común de los prompts no bastaba para evitarlo.** Cerré I-31 (el hueco de la ruta asíncrona) escribiendo su "Impacto en fases posteriores" con instrucciones concretas para la Fase 5 y la Fase 7 — y di la fase por entregada sin ir a editar esas dos secciones. El dueño del producto lo notó y preguntó explícitamente si el traspaso se había ejecutado; sólo entonces se hizo la edición en el sitio (Fase 5, Fase 7 y su prompt en el Apéndice G, más el prompt histórico de la propia Fase 4). El "Preámbulo común" del Apéndice G ya decía "edición en el sitio de las fases que invalides", pero una frase de una línea, sin un paso de auto-verificación, es fácil de dar por satisfecha con sólo la columna de impacto del Registro — que documenta la intención, no la ejecuta. Se reforzaron dos sitios: el paso 2 del Protocolo de traspaso (§"Modelo recomendado por fase") ahora dice explícitamente que la columna de impacto **no es** el traspaso, y se añadió un paso 5 de auto-verificación obligatoria antes de entregar; el preámbulo común del Apéndice G se reescribió con la misma exigencia y se extendió a cubrir también los prompts del propio Apéndice G, no sólo las secciones de "Plan por fases" (el prompt de Fase 4 citaba una `section_path` de 2 niveles que ya no era cierta, y nadie lo había tocado). | **Toda fase futura:** el paso 5 nuevo del Protocolo de traspaso es una lista de verificación literal — antes de entregar, releer la propia columna de impacto que acabas de escribir y confirmar con un grep (`revisado en I-NN`) que cada fase nombrada ya quedó editada, no darlo por hecho porque "ya lo anoté". **Quien mantenga este documento:** si el Apéndice G crece o se reorganiza, la disciplina de "edición en el sitio" tiene que cubrir explícitamente los prompts de arranque, que son un documento de facto independiente de las secciones de especificación y se desincronizan igual de fácil. |
| I-34 | 5 | Opus 5 | **Fase 5 cerrada: T2 corre por la ruta síncrona, `libvips` de producción ya trae poppler, y los dos DPI salen de mediciones, no de una elección.** **(a) Ruta decidida (cierra la mitad síncrona del hueco de I-31): la síncrona**, `SingleFileChunkingService`/`pdf_mixed`. Dos razones estructurales: T2 necesita el binario de la página en el instante en que rasteriza, y en la ruta asíncrona `page.cleanup` ya corrió cuando vuelve el resultado del Batch API; y esa ruta es la única que la Fase 4 hila hasta el cuerpo del chunk. `VisionTopologyExtractor.derive` toma un binario y devuelve aristas, así que **no** queda acoplado a la ruta: la opción (a) de la Fase 7 sirve para los dos tiers. **(b) `VipsForeignLoadPdfBuffer` existe en la imagen de producción — no hay línea de apt.** Verificado por dependencias, no por suposición: `ruby:3.4.7-slim` es `debian:trixie-slim` (anotación `org.opencontainers.image.base.name` del manifest de Docker Hub) y en trixie el paquete `libvips` que instala `Dockerfile:19` resuelve a `libvips42t64`, que depende de `libpoppler-glib8`. No pude ejecutar `vips -l` dentro de la imagen (no hay demonio de Docker en este entorno), así que la evidencia es la cadena de dependencias más un test ejecutable (`pdf_page_rasterizer_test.rb` afirma que el loader existe allí donde corra la suite). **(c) DPI medidos.** Página: **150**, que es exactamente la resolución a la que el Gate A y el Gate A-bis leyeron su verdad-terreno humana (`pdftoppm -r 150`, `script/gate_a/zoom.py`; `tmp/pdfs/holdout-page-*.png` son 2000×1125 para una página de 960×540 pt) — el Gate B mide T2 contra esa verdad-terreno, así que T2 recibe los mismos píxeles que tuvieron los humanos; comprobado con visión sobre la página 17, donde los números de borne se leen desde 110 DPI. Crops: **200**, el techo de la distribución medida de densidad nativa de colocación de las 1 646 imágenes pequeñas del documento (p50 **198,7**, p90 **202,6**, máx 274,7 DPI): por debajo se tiran píxeles que el PDF tiene, por encima sólo se interpola la foto. Un tercer número, `MAX_LONG_EDGE_PX = 2000`, degrada el DPI (nunca lo sube) si el media box es mayor, para acotar el coste por píxeles y no por tamaño de página. **(d) Crops anclados reusando la Fase 3b, no reimplementándola** (lo que I-20 pidió): `TopologyEdgeDeriver.label_for_image` es `outranked_on_an_image?` leído hacia adelante — la etiqueta que nombra un gráfico es la que ninguna otra etiqueta impresa con otro nombre tiene más cerca, con la misma tolerancia medida de 25 pt y las mismas exclusiones (rotadas, no-nombres). Medido sobre las 98 páginas: **1 345 de 1 646** imágenes pequeñas (81,7 %) resuelven etiqueta; por página p50 **15**, p90 24, máx 33; **19 páginas dan 0**, y son exactamente la portada más las 18 divisoras del Apéndice E. Las imágenes de fondo a página completa quedan inertes gratis (todas las etiquetas están a 0,00 de ellas, así que ninguna es estrictamente la más cercana). **(e) Verificado en vivo, con autorización explícita** (precedente I-06: no se gasta sin pedirlo) sobre las páginas 3, 17 y 63. Página **17** —el contraejemplo canónico de I-15, donde T1 emite `[]` y hay ~15 relaciones con número de borne— devuelve **20 relaciones**, todas revisadas contra la lámina renderizada y todas correctas salvo el reparto de extremos en los tramos compartidos; transcribe los erratas del documento tal cual (`TEPERATURA CUARTO MAQ.`, `PUERTAS EXTERORES`, `STOP REVISON`), que es la regla de verbatim funcionando. Página **3**: T1 aporta 2 aristas y T2 **4 distintas**, con las 2 de T1 correctamente descartadas por `drop_traced` — la política "T1 gana" funciona en vivo. Página **63**: 13 aristas, y ahí aparecieron los dos hallazgos siguientes. **Coste medido: $0,0675-0,0796 por página** (≈5 400 tokens de entrada, ≈1 700 de salida; tarifas `claude-opus-4-8-direct` de `BedrockQuery::BEDROCK_PRICING`), **~$5,40** por las 80 páginas T2 del documento en API directa, ~$2,70 en Batch. Gasto total de la verificación: **$0,28**. **(f) Defecto encontrado y corregido en la propia fase:** sin `locale`, el modelo escribía la `evidence` en inglés para una página en español, y esa cadena acaba en el mismo cuerpo de chunk que la `evidence` española de T1 y se cita verbatim al técnico (Fase 6b). Se añadió `locale:` al prompt y al extractor, con la convención que ya usa `BatchChunkingPrompt` para `summary`, y se re-verificó en vivo: la evidencia sale en español y los extremos siguen siendo transcripción literal. **(g) Alcance no tocado:** `components` (identidad de componente pequeño) se devuelve y se loguea pero **no** se renderiza en ningún chunk — existe para que el Gate B pueda medir la capacidad no-relacional a la que el plan permite degradar T2, y añadir un tipo de registro nuevo no está en la Definición de terminado de esta fase. Verificado: `bin/rails test` **2174 runs / 0 failures** (2123 antes); `bin/rubocop` **478 files / 0 offenses**; ambos flags apagados por defecto. | **Gate B:** la política de conflicto ya está implementada (provisional) y el coste por página ya está medido — este gate los confirma, no los escribe; T2 **no ve** las aristas de T1 y no debe verlas nunca; hay una línea de log `vision_topology_page` con el embudo de rechazos por página, que es el embudo del Gate A para T2. **Fase 7:** la opción (a) del ⚠️ de I-31 ahora cubre los dos tiers y es la recomendada; el precio es que T2 corre por API directa (~$5,40 el documento). La opción (b) —capa de persistencia keyed por `custom_id`— **sigue sin dueño** y sigue siendo lo único que haría que la ruta asíncrona lleve aristas. **Cualquier fase que añada un cuarto llamador** a `PdfLayoutExtractor`/`TopologyEdgeDeriver` debe extender `allowed_callers` en ambos tests (I-32); esta fase añadió el tercero y amplió la regexp del guardia del derivador para cubrir también `label_for_image`. |
| I-35 | 5 | Opus 5 | **El `RECORD_ID` de una arista `vision` no es idempotente, y la Definición de terminado de la Fase 4 no lo prometía para T2 aunque se lea como si lo hiciera.** La Fase 4 hizo idempotente el `RECORD_ID` "sobre geometría" metiendo `derivation`/`derivation_evidence` en la huella (I-31), y eso funciona porque la `evidence` de T1 es una cadena determinista construida por Rails desde coordenadas. La `evidence` de T2 es prosa de un modelo: medido en las dos corridas en vivo de la página 17, la misma arista `32 ↔ CERROJOS CABINA` salió con dos redacciones distintas, y una de las corridas encontró 20 relaciones donde la otra encontró 19 (apareció `78 ↔ CERROJOS CABINA`, que la primera se saltó). Por tanto: re-ingestar la misma página con T2 produce **otros `RECORD_ID`** y puede producir **otro conteo de aristas**. No es un defecto que se pueda arreglar sin cambiar qué es la evidencia de visión (p. ej. huella sólo sobre `from`/`to`, que perdería la distinción entre dos lecturas contradictorias del mismo par — precisamente lo que el Gate B necesita ver). Se deja registrado, no parcheado. | **Fase 7:** un re-run del shadow ingest **no es un no-op** para las aristas de visión; la corrida de 6 páginas y la de 98 no comparten IDs de registro de topología; el "delta de conteo de chunks" hay que leerlo por conteo, no por identidad de registros. **Fase 8:** un `required` que cite la `evidence` de una arista `vision` literalmente falla en la siguiente corrida — usa los extremos, que sí son transcripción. **Gate B:** la no-determinación es también una métrica: correr la misma página dos veces y comparar es la forma más barata de estimar la varianza de T2 antes de fijar un umbral. |
| I-36 | 5 | Opus 5 | **T2 compone extremos que no están impresos, y su precisión no es uniforme por tipo de lámina.** Dos observaciones de la corrida en vivo de la página 63, ambas del mismo sitio y ninguna arreglada en esta fase porque iterar el prompt contra un umbral **es** el Gate B. **(a) Extremos compuestos:** emitió `J10-3`, `J12-7`, `J23-1`. La página imprime el nombre del conector (`J10`) y el número de borne (`3`) por separado; la cadena unida no existe en el documento. Es más útil para un técnico que un `3` desnudo y a la vez es un token que ninguna búsqueda literal del PDF encuentra, y contradice la regla de transcripción verbatim del propio prompt. Tres salidas posibles, a decidir en el Gate B: normalizar (extremo = número de borne, conector dentro de `evidence`), aceptarlo como convención documentada, o prohibirlo en el prompt. **(b) Precisión desigual:** en la misma página `J10-3` aparece conectado a **dos** dispositivos distintos (`CERRADURAS EXTERIORES` y `LIMITADOR CABINA`) con colores de cable **distintos** en la evidencia (amarillo y rojo); al menos una de las dos es falsa. La página 17 (una regleta frontal, cables cortos y directos) se lee prácticamente perfecta; la 63 (dos conectores, cables largos que cruzan la lámina y pasan por varios dispositivos) no. Los guardas de `VisionTopologyExtractor` no pueden atrapar esto: son de forma (extremo citable, evidencia suficiente, par único), no de coherencia física entre aristas. | **Gate B:** mide precisión **por tipo de lámina**, no en agregado — el número agregado va a esconder que un tipo de página está bien y otro no, y la decisión de degradar T2 a campos no-relacionales debería poder tomarse por tipo de lámina y no para todo el documento. La coherencia entre aristas (un mismo borne no puede salir a dos dispositivos por dos cables de colores distintos) es un guardia candidato que esta fase deliberadamente no escribió sin datos. **Fase 8:** no escribas `required` con extremos compuestos (`J10-3`) hasta que el Gate B decida si se normalizan. |
| I-37 | 5 | Opus 5 | **La ruta síncrona no existe en producción, y la premisa de I-31 ("no hay dónde persistirlas") es falsa. Las dos cosas se descubrieron porque el dueño del producto preguntó, no porque yo las comprobara.** **(a) `SingleFileChunkingService` no es alcanzable desde el piloto.** `CustomChunkingPipeline#upload_and_chunk_one` (:132-146) tiene exactamente dos salidas: un PDF de más de `SYNC_PAGES = 2` páginas va a `SubmitManualBatchJob` (Batch API), y **cualquier otra cosa levanta `PerimeterError`**. No queda ninguna rama que llame al servicio síncrono; el bulk ZIP va por `BatchIngestionService`, también Batch. `SingleFileChunkingService` sólo lo alcanzan `Gate9V1Validation` y los tests. Subir el umbral `WEB_SYNC_PDF_PAGE_THRESHOLD` **no** abre la ruta síncrona: manda más documentos a la rama del `PerimeterError`. Consecuencia: la decisión de ruta de I-34, tal como se mergeó, dejaba a T2 sin poder dispararse nunca en producción — y a T1 igual desde la Fase 4. El código era correcto y estaba probado; simplemente no había forma de que corriera. **(b) La fila durable ya existía.** `web_manual_batches` es una fila de PostgreSQL cuyo `jsonb page_customs` ya cruza exactamente el límite que I-31 declaró intransitable: `IngestManualBatchResultsJob#context_from_record` reconstruye **todo** el contexto del batch desde ahí, horas después. I-31 no se equivocó en el *qué* (las aristas no cruzaban) sino en el *por qué* ("no hay dónde persistirlas"), y ese porqué falso es lo que dejó el hueco sin dueño durante dos fases. **(c) Cerrado para los dos tiers.** Migración `page_topology_edges` (`jsonb`, default `{}`) en `web_manual_batches`; `ManualBatchIngestionService#topology_for_page` deriva T1 **y** llama a T2 en el mismo sitio donde ya corría `layout_digest_for`, es decir **antes** de que el `ensure` de `submit!` libere los binarios de página; `SubmitManualBatchJob` persiste el mapa; `IngestManualBatchResultsJob` lo lee y adjunta las aristas de cada página a su `page_result` bajo la **misma** clave `topology_edges` que `ChunkMergerService` ya consumía. Cero cambios en el merger y en el parser. **(d) Detalle que había que comprobar y se comprobó con test:** JSONB devuelve las aristas con claves **string** y `method` como string (`"vision"`, no `:vision`); `BatchResultsParserService#edge_value` y `#allowlisted_value` ya aceptan ambas formas, y el test de nivel de job fija que una arista `leader_line` persistida y una `vision` persistida se renderizan las dos en el cuerpo con su `DERIVATION` correcta y con `topology_edge_count = 2` en el sidecar. **(e) Límite operativo conocido, medido por aritmética, no implementado:** las llamadas de visión ocurren **en serie** dentro de `SubmitManualBatchJob`, antes de enviar el batch. A $0,0796 y ~25 s por página (I-34), un documento de 98 páginas tarda del orden de **40-50 minutos** en enviarse. Es un job de fondo y el batch en sí tarda hasta 24 h, así que no bloquea a ningún usuario, pero no es gratis. La mitigación obvia es el patrón que ya existe en `SingleFileChunkingService#chunk_pages_parallel` (`Concurrent::Promises` con `FileMultimodalRouter::MAX_PARALLEL_PAGES = 8`), que lo bajaría a ~6 minutos; no se implementó aquí porque añadir concurrencia no hace falta para la corrección y el Gate B va a producir el número de reloj real. Verificado: `bin/rails test` **2180 runs / 0 failures**; `bin/rubocop` **479 files / 0 offenses**; ambos flags apagados por defecto y con ellos apagados `page_topology_edges` queda vacío y el cuerpo del chunk es byte-idéntico. | **Fase 7:** la opción (b) del ⚠️ de I-31 **ya está hecha**, no es alcance de esa fase. `script/shadow_ingest_v8.rb` puede reutilizar `ManualBatchIngestionService` tal cual y las aristas de los dos tiers llegarán al chunk — que era justo lo que I-31 decía que no pasaría. Además, por Batch la topología de visión cuesta la mitad (~$2,70 en vez de ~$5,40 por el documento), así que la opción (a) ya no es la recomendada. ⚠️ **Cifra corregida en I-38: eso era falso** — la visión paga API directa siempre, ~$5,40 por el documento, porque se resuelve antes del envío del batch. La opción (a) tampoco es más barata. Lo que sí hay que verificar leyendo el cuerpo escrito sigue en pie. **Gate B:** si mide sobre la ruta real de ingesta en vez de con un script propio, T2 corre por `ManualBatchIngestionService` y el coste es de Batch; y el límite de (e) le dice cuánto va a tardar su corrida. **Fase 4:** su nota de I-31 sobre el hueco asíncrono queda cerrada; el invariante de la fase (flag apagado ⇒ byte-idéntico) se mantiene con test en la ruta nueva. **Cualquier fase futura que lea `page_topology_edges`:** las claves son strings de JSONB, no enteros ni símbolos. |
| I-38 | 5 | Opus 5 | **Corrección de I-37: la llamada de visión de T2 NO se abarata por correr dentro de la ruta de Batch, y yo escribí cinco veces que sí.** El dueño del producto lo cuestionó ("se van a llamar a las APIs en batch, que cuesta 50 % menos") y al comprobarlo el error era mío, no suyo. Lo que ocurre de verdad: `ManualBatchIngestionService` manda las llamadas de **chunking** al Anthropic Batch API (50 % de descuento, correcto), pero `VisionTopologyExtractor` sale por `ClaudeChunkingClient#call` → `messages.stream`, que es la **Messages API directa**, y tiene que hacerlo así por construcción: la visión debe resolverse **antes** de enviar el batch, mientras `page.binary` existe, para que sus aristas se puedan persistir en `page_topology_edges`. Un resultado de batch llega horas después, cuando ya no hay binario ni sitio donde encajarlo en el mismo viaje. Por tanto **T2 cuesta ~$0,0796/página y ~$5,40 por las 80 páginas T2 del documento, siempre**, con ruta asíncrona o sin ella; el ~$2,70 que I-37 escribió en cinco sitios (sección de la Fase 5, sección y prompt del Gate B, sección y prompt de la Fase 7) era el precio de una ruta que **no existe**. Corregidos los cinco. **Qué haría falta para tener el precio de Batch en visión:** un batch propio de T2 —enviar las N páginas rasterizadas como un segundo lote, persistir su `custom_id` igual que ya se hace con el chunking, y leer sus resultados en un job aparte antes de que el chunking se parsee, o bien reordenar el pipeline para que el parseo espere a los dos lotes—. Es trabajo nuevo y no trivial: introduce una dependencia de orden entre dos batches asíncronos que hoy no existe. Ahorro: ~$2,70 por documento de 98 páginas. No se implementó y no se recomienda antes del Gate B, que es quien decide si T2 se queda con las relaciones. | **Gate B:** presupuesta API directa para toda la visión; no existe versión barata. Una pasada sobre las 80 páginas cuesta ~$6,40 (43 % del presupuesto de $15 fijado por el dueño), así que mide sobre el conjunto de ~25 páginas donde está la verdad-terreno. **Fase 7:** el shadow ingest de las 98 páginas paga ~$5,40 de visión, no ~$2,70; escríbelo así en el presupuesto del informe. **Quien quiera el descuento:** el diseño del segundo batch está esbozado arriba, con su coste de complejidad — decidirlo después del Gate B, no antes. |
| I-39 | Gate B | Opus 5 | **Gate B ejecutado: T2 NO alcanza el umbral en relaciones y SÍ lo alcanza en identidad de componente; la degradación prevista queda aplicada en código.** Medido sobre **102 relaciones juzgadas una a una contra la lámina renderizada** (15 páginas, la regla de juicio está en el §1.2 del informe): **88,2 % de precisión, límite inferior Clopper-Pearson al 95 % = 81,6 %**, contra el 85 % que el dueño fijó. **El agregado esconde la mitad de la historia y por eso el gate pedía el desglose:** en láminas de regleta frontal con bornes numerados grandes (tipo pág. 17) T2 acierta **20 de 20** (LI 86,1 %); en conectores pequeños dedicados (págs. 97, 91, 77, 22) **17 de 17** (LI 83,8 %); en láminas de regleta o conector denso con etiquetas de hilo apiladas (tipo págs. 63, 78, 93) baja a **53 de 65, 81,5 % (LI 71,8 %)**. La identidad de componente —el campo no-relacional— sale **38 de 38, LI 92,4 %**, y es capacidad que T1 no puede producir en absoluto. Aplicado: nuevo flag `INGESTION_VISION_TIER_RELATIONS_ENABLED`, apagado por defecto e independiente de `INGESTION_VISION_TIER_ENABLED`, más `VisionTopologyExtractor#drop_relations`, que descarta las aristas **después** de sanearlas y las cuenta en `rejections.relations_disabled_by_gate_b`, para que el embudo siga midiendo cuánta cobertura cuesta la degradación. Dos tests nuevos fijan el defecto (componentes sí, aristas no) y el interruptor. La política de conflicto **T1 gana siempre** se confirma sin cambios; los extremos compuestos de I-36 (`J10-3`) se **aceptan como convención documentada** porque son más precisos que el conector desnudo de T1, no menos. Informe: `docs/rag/gate_b_calibracion_vision.md`. Coste real **$2,2216** de los $15 autorizados; coste por página medido **$0,0648** (rango $0,0391-0,0965; 5 764 tokens de entrada y 1 437 de salida de media), que confirma la proyección de I-34 de ~$5,18 por las 80 páginas T2. Verificado: `bin/rails test` 2182 runs / 0 failures; `bin/rubocop` limpio (479 files). | **Fase 7: bloqueada otra vez, y por una decisión humana, no por trabajo** — con las relaciones apagadas el shadow ingest escribiría las aristas de T1 solas, que es lo que la decisión humana #4 prohíbe expresamente; abierta la **decisión humana #6** con sus tres opciones y el coste de cada una. **Fase 8:** el bullet de `required` de topología de visión se queda sin sujeto (no hay aristas `vision`) y entra un campo nuevo que evaluar, `documented_components`, cuyo `required` es la etiqueta impresa y nunca el `canonical_component`. Secciones editadas en el sitio con el marcador `⚠️ revisado en I-39`. |
| I-40 | Gate B | Opus 5 | **9 de los 12 errores son el mismo error, y no es una alucinación: es la celda vecina.** T2 lee bien el nombre impreso y bien el dispositivo, y asigna el conductor a la **celda equivocada de una fila de bornes**: `SE5` donde el verde sale de `SE7` (pág. 78), `109` donde el rojo sale de `111` (pág. 56), `P29` donde el cable va a `P36` (pág. 63), `71` y `ZN` intercambiados (pág. 93). Nunca inventa un nombre que no esté impreso; se desplaza una o dos posiciones a lo largo de la regleta. Los 3 errores restantes son de otra clase: dos pares borne↔borne del mismo bloque que no están unidos por nada (`20 ↔ SL`, `38 ↔ 39`, ambos con un extremo **sin hilo**) y una confusión entre un componente y el número de pieza impreso en su cuerpo (`PTC MOTOR ↔ NTC 3D-5`, que son el mismo objeto). **Por qué importa el matiz:** un `TOPOLOGY_EDGE` con el borne vecino es el error exacto que un técnico cablearía, así que es peor que ningún registro — es lo que hace defendible apagar las relaciones en vez de publicarlas con una advertencia. **La palanca que sí ataca este fallo no es un prompt:** los 9 errores ocurren donde la fila ocupa 40-60 px a 150 dpi y **desaparecen al ampliar** — cada uno se resolvió sin ambigüedad recortando la zona a 300 dpi durante el juicio. `PdfPageRasterizer#crop` ya existe y `build_crops` ya recorta, pero sólo imágenes pequeñas rotuladas: una regleta es un ráster grande, nunca `size_class: :small`, así que el modelo no recibe la ampliación que el juez humano necesitó. | **Fase 5b propuesta y no ejecutada:** mandar la fila de bornes como recorte a 300 dpi junto a la página completa. Es una hipótesis falsable —debería mover el tipo C y dejar el tipo A y el B donde están— y cuesta una pasada de 23 páginas (~$1,50) comprobarla. Registrada como opción (c) de la decisión humana #6 y en el §10 del informe. Ninguna fase depende de ella hoy. |
| I-41 | Gate B | Opus 5 | **La verdad-terreno gratis de T1 no sirve, y la causa no era el tamaño de la muestra: es la granularidad.** El gate se diseñó sobre la idea de puntuar T2 contra las 19 aristas de T1 sin trabajo humano. Medido: T2 reproduce **2** de las 19 cadena a cadena, **4** si se le quita el número de pin a un extremo, y **15 no aparecen de ninguna forma**. La razón no es desacuerdo sino que **T2 lee el pin donde T1 lee el conector** (`X114 1 ↔ PTC MOTOR` frente a `PTC MOTOR ↔ X114`): T2 es más preciso, y a la vez emite otra cadena. Las 15 restantes son páginas donde los dos motores leyeron **zonas distintas de la misma lámina** (pág. 44: T1 encuentra `LIMITADOR ↔ C300`, T2 emite 9 relaciones de otra regleta y ninguna de ésa). **Consecuencia sobre código ya mergeado:** `VisionTopologyExtractor#drop_traced` compara pares normalizados y por tanto **casi nunca se dispara** — sobre las 19 aristas de T1 habría bloqueado 2. La política "T1 gana" es correcta y a la vez prácticamente inerte. | **Fase 7:** si algún día se reactivan las relaciones de visión, hace falta normalizar el extremo (`X114 1` → `X114`) **antes** de comparar en `drop_traced`, o el mismo hecho llegará al cuerpo del chunk dos veces, con dos redacciones y dos `RECORD_ID`. Anotado en el sitio en la sección de la Fase 7. Hoy inerte: sin relaciones de visión no hay nada que deduplicar. |
| I-42 | Gate B | Opus 5 | **Una iteración de prompt medida no movió la precisión, y la segunda no se pudo medir porque la cuenta se quedó sin saldo.** `vision_topology_v2` (huella `0a8fbd6f98b0…`) añadió cuatro reglas contra los tres modos de fallo de I-40, entre ellas **omitir la relación cuando no se puede resolver una celda de su vecina**. Medido sobre las 10 páginas donde se concentraban los errores, con el mismo juez y la misma regla: **86,5 % → 87,9 % de precisión (dentro del ruido) a cambio de −26 % de relaciones emitidas** (89 → 66). Arregló casos concretos (la pág. 39 dejó de emitir el falso `PTC MOTOR ↔ NTC 3D-5`; la pág. 3 pasó a 2 de 2; la pág. 63 corrigió el intercambio P28/P29) y rompió otros: la pág. 97 cayó de **14 relaciones correctas a 4** y la pág. 76 de 4/5 a 2/4, y aparecieron extremos con dos formatos en la misma página (`J10-2 (P35B)`, o el índice de pin `1` en lugar de la etiqueta impresa `75`), que es justo lo que el contrato v8 no puede tener. **Lectura del resultado: el error dominante es perceptivo, no instruccional** — pedirle al modelo que se abstenga cuando duda no le enseña a distinguir `SE5` de `SE7`, le enseña a callarse también donde acertaba. `vision_topology_v3` (huella `36f8c3bb3a8d…`) conserva de v2 sólo lo que arregló una clase de error sin costar cobertura y **elimina la cláusula de omisión** — pero **no se ejecutó ni una llamada con ese texto**: la API devolvió `400 invalid_request_error: "Your credit balance is too low"` en las 10 páginas. El presupuesto del gate estaba al 15 %. | **Quien reanude:** `vision_topology_v3` está en el repositorio como texto activo y **no está medido**. Con las relaciones apagadas no cambia ningún `TOPOLOGY_EDGE`, pero sí cambia la prosa de `documented_components`, que tampoco está medida bajo v3. Antes de creerle nada: recargar saldo, correr las mismas 23 páginas con la misma regla de juicio del §1.2 del informe y comparar contra el §2. La huella del prompt va en cada línea `vision_topology_page`, así que cualquier medición futura es atribuible al texto exacto que la produjo. |
| I-43 | Gate B | Opus 5 | **El no determinismo de T2 existe, no toca la precisión, y está acotado a las relaciones en serie (precisa I-35).** Dos corridas de la página 17 con el **mismo** prompt v1, separadas por horas: **20 relaciones las dos veces, 17 idénticas byte a byte, 3 distintas**. Y las 3 son la misma decisión: `33 ↔ BOTONERA REVISION` frente a `33 ↔ ACUÑAMIENTO`, `72 ↔ BOTONERA REVISION` frente a `72 ↔ ACUÑAMIENTO`, `16 ↔ STOP FOSO` frente a `16 ↔ POLEA TENSORA`. **Las seis son correctas**: esos bornes están en serie con todos esos dispositivos, y lo que varía no es el acierto sino **cuál de los dispositivos del recorrido elige nombrar como extremo lejano**. I-35 medía "19 y 20 relaciones" y lo leía como varianza de volumen; medido con más muestra, el volumen fue idéntico y la varianza está en un sitio concreto. | Dos correcciones a lo que I-35 dejó escrito. **(1) No hay que inflar el tamaño de muestra por no determinismo:** las dos corridas puntúan igual, así que la varianza no entra en el intervalo de confianza de la precisión. **(2) La huella del `RECORD_ID` sí se rompe, pero sólo en las relaciones en serie:** las 17 directas fueron reproducibles byte a byte. Si algún día se reactivan las relaciones de visión, la huella idempotente no puede incluir el extremo lejano de una serie. Anotado en el sitio en la Fase 7. |
| I-44 | 5b | Opus 5 | **`CROP_DPI = 200` nunca ocurrió: todos los recortes de este documento se venían rasterizando a 150 dpi desde la Fase 5.** Encontrado al implementar las teselas de la Fase 5b, porque salían a 150 dpi en vez de a los 300 pedidos. Causa: `PdfPageRasterizer#effective_dpi` degrada el DPI para que el **lado largo de la página** no pase de `MAX_LONG_EDGE_PX = 2000`, y `render` volvía a aplicar ese techo aunque lo que se emitiera fuese un recorte pequeño. Con una página de 960 pt el techo sale 150 dpi, así que el `CROP_DPI = 200` que la Fase 5 documentó con una medición cuidadosa (densidad nativa p50 198,7 dpi de las 1 646 imágenes pequeñas) se degradaba en silencio a 150 en **todas** las llamadas, incluidas las 23 páginas del Gate B. Arreglado: el techo se calcula sobre la región que se emite, no sobre la página de la que se recorta; `render` recibe el DPI ya resuelto y no vuelve a recortarlo; `Raster#dpi` informa el DPI real y no el que se pidió. Dos tests nuevos fijan las dos mitades (un recorte pequeño en una página enorme conserva su DPI; un recorte enorme sigue degradándose). | **Cambia la entrada de T2 sin que nadie lo pidiera:** los recortes de componente pasan de 150 a 200 dpi. La medición de identidad de componente del Gate B (38/38) se hizo a 150 dpi, así que sigue siendo válida como suelo, no como descripción de lo que hará el sistema a partir de ahora. Quien mida la Fase 5b o v3 arrastra este cambio en la misma corrida: si el número se mueve, **no se puede atribuir sólo a las teselas**. Anotado en la sección de la Fase 5b. |
| I-45 | 5b | Opus 5 | **La fila de bornes no se puede localizar desde la geometría, así que la Fase 5b se implementa sin detector: teselas.** Antes de escribir nada se probaron los dos caminos baratos y los dos fallaron, medido: (a) **agrupar palabras cortas alineadas** — los nombres de celda no están en la capa de texto; la pág. 78 tiene 35 palabras y ninguna es `SFH`/`SNH`/`SE5`…; la pág. 93 tiene 49 y ninguna es un `71`/`ZN`; (b) **agrupar `rects` del mismo tamaño en una fila** — los `rects` que devuelve `PdfLayoutExtractor` son mayoritariamente marcos de recorte de página (67-116 rects idénticos de `[0,0,960,540]` por página), y sólo la pág. 93 expone las celdas reales. Es la misma causa que I-15 diagnosticó para T1, vista desde el otro lado: **la regleta es una foto**. Implementado en su lugar `PdfPageRasterizer#tiles`: 3×2 teselas con 10 % de solape a 300 dpi (~1500×1271 px en este documento), enviadas tras la página completa como `ZOOM n of 6` y descritas en el prompt como resolución añadida, no como contenido nuevo. Flag propio `INGESTION_VISION_TIER_ZOOM_TILES`, apagado. **Verificado sin gastar API**: volcada a disco la tesela 4 de la pág. 78 y leída con visión, `SFH SNH SE5 SE6 SE7 SE8 SE9` son legibles y se distingue que el verde sale de SE5, el amarillo de SE6 y el rojo de SE7 — los dos datos exactos que T2 falló ahí. Coste proyectado: +~15 800 tokens de entrada por página, $0,065 → ~$0,14/página, ~$3,30 la pasada de 23. Verificado: `bin/rails test` 2187 runs / 0 failures; `bin/rubocop` limpio (479 files). | **Nada depende de esto y nada cambia hasta que se mida**: el flag está apagado. La predicción falsable está escrita en la sección de la Fase 5b **antes** de medir —sólo el tipo C debe moverse— para que el resultado no se pueda reinterpretar después. Si el tipo C no sube, el veredicto del Gate B pasa de provisional a definitivo y la degradación a campos no-relacionales deja de ser una espera. El prompt de copiar y pegar está en el Apéndice G bajo `Fase 5b`. |
| I-46 | Gate B | Opus 5 | **El 85 % no venía de ningún criterio, y medido el gate la conclusión no es bajarlo sino cambiar de palanca.** El dueño preguntó de dónde salía; la respuesta honesta es que de una intuición razonable, no de una derivación. Lo que sí se puede afirmar con los datos: (a) 85 % es "1 de cada 7 relaciones mal", que para un dato **afirmado** a un técnico ya es permisivo, y el modo de fallo medido —el borne vecino— no es un error que se note, es uno que se cablea; (b) el umbral correcto depende de **qué hace el sistema con la relación**, no de la estadística: citarla como instrucción pide >95 %, citarla con calificador obligatorio de "verifíquelo en la lámina" hace defendible el 85 %, y usarla sólo para recuperar el chunk sin citarla nunca la hace tolerable incluso al 70 %; (c) **existe una palanca mejor que mover el número**: los tipos de lámina A y B juntos dan **37/37, LI 92,2 %**, y el problema está localizado en el tipo C, así que filtrar por tipo publicaría las buenas sin tocar el umbral. Hoy no se puede filtrar porque la regleta es una foto (I-45), y eso es justo lo que la Fase 5b intenta cambiar. | Anotado en el sitio, en la sección del Gate B junto al umbral. **Recomendación registrada: no mover el 85 % sin mover el régimen de uso.** Un umbral más bajo sólo es defendible acompañado del calificador obligatorio (trabajo de la Fase 6, no existe hoy) o del uso sólo-recuperación. Cambiar el número sin cambiar el uso es cambiar la vara para que el resultado pase, y quedaría registrado como tal. |
| I-47 | 5b | Opus 5 | **Las teselas de zoom se midieron y la hipótesis está refutada: el flag no se enciende.** 278 relaciones de `tmp/gate_b_5b.json` juzgadas una a una con visión contra la lámina renderizada, con la regla del §1.2 sin cambiar, ampliando a 300-600 dpi cada fila de bornes dudosa. **Agregado 246/278 = 88,49 %, LI Clopper-Pearson 84,14 % — por debajo del 85 %.** La predicción escrita antes de medir falla en las dos direcciones: (a) el tipo C, que debía subir de 81,5 % hacia el 95 %, **sobre las mismas 10 páginas del §2 pasa a 81,0 % (81/100, LI 71,93 %): no se mueve** — el 85,7 % que sale del tipo C completo es un artefacto de que el conjunto creció de 10 a 18 páginas con 96 relaciones fáciles; (b) los tipos A y B, que debían quedarse quietos al 100 %, **bajan a 95,00 % (19/20) y 95,16 % (59/62)**: con teselas el modelo emite mucho más (pág. 91: 1→14 relaciones; pág. 22: 2→17) y en ese volumen nuevo aparecen los primeros fallos que esos tipos no tenían, incluida una regresión pura en la pág. 17 (`75 ↔ SOBRECARGA`, que v1 acertaba, pasa a `75 ↔ BOTONERA REVISION`). **El zoom arregló exactamente lo que I-40 predijo y sólo eso** —la pág. 93 pasa de 9/11 a 15/15, la 78 acierta verde=SE5 y rojo=SE7, la 56 pone el rojo en 111— **pero no eliminó el modo de fallo: lo desplazó.** 21 de los 32 errores siguen siendo un extremo mal leído, y ya no a una o dos celdas sino a **dos y tres posiciones** (`SFH` por `SE5` en las págs. 44 y 76, `SFA` por `SE2`, `4` por `1` en la pág. 3, `JC3-6`↔`JC3-7` intercambiados). Los 11 restantes son de la segunda mitad de la regla del §1.2 —serie con intermedio no nombrado en la `evidence`— y son casi todos nuevos, porque el zoom hizo que el modelo intentara series largas que antes ni emitía; sin contarlos el agregado sería 92,45 % (LI 88,68 %), pero relajar la regla después de ver el resultado es justo lo que el §1.2 se escribió para impedir. Coste real **$3,7559** (previsto ~$3,30), **$0,1633/página**, 22 813 tokens de entrada por página frente a 5 764 — proyección a las 80 páginas T2: **~$13,06** en vez de ~$5,18. Las teselas sí llegaron y el modelo las usó: varias `evidence` de la pág. 95 las citan literalmente (*"…TEMPERATURA MOTOR (zoom 4)"*). | **Gate B: su veredicto es definitivo y la degradación del §9.3 pasa de provisional a permanente** — el §0 y el §10 del informe quedan marcados `⚠️ revisado en I-47`. **5b: cerrada, flag `INGESTION_VISION_TIER_ZOOM_TILES` apagado para siempre salvo que aparezca una hipótesis nueva.** **Paso 3 del plan (medir `vision_topology_v3`, ~$1,50): ya no hace falta**, v3 corrió aquí — ver I-48. **Fase 7: la decisión humana #6 pierde su opción (c)**; quedan (a) correr el A/B con identidad de componente y las 19 aristas de T1, o (b) no correrla. |
| I-48 | 5b | Opus 5 | **El experimento de la Fase 5b está confundido: cambiaron tres variables a la vez, y la corrida que lo demuestra es la misma que cierra I-42.** `tmp/gate_b_5b.json` declara `prompt_contract: vision_topology_v3` (fp `36f8c3bb8a…`), no v1. Así que respecto del §2 del informe cambiaron **las teselas**, **el prompt v3** y **la corrección de `MAX_LONG_EDGE_PX` de I-44** (los recortes de componente pasan de 150 a 200 dpi reales). El §10 del informe avisaba de la tercera; nadie avisó de la segunda porque el script no la fija, la hereda del prompt activo en el repo. **Ningún número del §2-bis puede atribuirse sólo a las teselas.** Esto **no** debilita el veredicto de I-47, que es negativo: con las tres palancas a favor el límite inferior sigue por debajo del 85 %. Sí impide la lectura contraria — con estos datos nadie puede afirmar "las teselas no sirven pero v3 sí", ni al revés. **Lo que sí queda medido es v3**, que era el cabo suelto de I-42: corrió sobre las 23 páginas del conjunto y sobre las mismas páginas del §2 arregla dos clases de error concretas (la confusión componente/número de pieza de la pág. 39 desaparece; la pág. 93 pasa de 9/11 a 15/15) sin la pérdida de cobertura que hundió a v2 (la pág. 97 sube de 14 a 21 relaciones, todas correctas, en vez de caer a 4). **Advertencia para quien mida algo aquí en el futuro:** `tmp/gate_b_run.rb` no fija ni registra en su salida qué contrato de prompt está activo más allá del campo `prompt_contract`; si el repo cambia de versión de prompt entre dos corridas, la comparación deja de ser válida sin que nada falle. | **5b/Gate B: toda comparación futura contra el §2 debe fijar el prompt explícitamente**, o declarar el confundido como aquí. **Paso 3 del plan ("Medir `vision_topology_v3`, el prompt escrito y nunca ejecutado"): se da por cerrado**, marcado en la tabla de los tres pasos y en el Apéndice G. **Fase 7: presupuestar visión con v3**, que es el texto activo del repo, no con v1. |
| I-49 | 7 (paso 2) | Opus 5 | **El script del PASO 1 pasó las cinco preguntas de fondo pero traía cuatro defectos, y su sesión no aplicó el Protocolo de traspaso.** Las cinco respuestas del prompt B, verificadas leyendo el código y no el comentario de cabecera: **(1) no borra nada.** Cero llamadas directas, fijado por test sobre el fuente. La ruta indirecta peligrosa sí existía y está cerrada: `BatchResultsParserService:390` llama `delete_existing_chunks(prefix)` **precisamente cuando `ingestion_path == manual_batch_v1`**, que es el que usa la Fase 7, y habría barrido el prefijo nuevo; la guarda `@s3.respond_to?(:delete_prefix)` de `:484-485` no se dispara porque la fachada `WriteOnlyS3` sólo delega `upload_text` y `bucket_name`. Los dos únicos borrados reales del recorrido son `Rails.cache.delete('kb_ingestion_info')` (`ingestion_status_service.rb:116`, estado de UI) y ninguno en S3 ni en el índice; el `start_ingestion_job` sobre todo el data source no borra, pero es la única llamada que puede mover el índice de producción, así que conviene comprobar `job_statistics(job_id)[:deleted] == 0` después. **(2) sí escribe bajo uid nuevo**, con guarda explícita contra el uid de producción, y los índices únicos de `kb_documents` y `web_manual_batches` no colisionan porque el `s3_key` lleva el uid. **(3) I-31 quedó cerrado por reutilización, no por trabajo nuevo, y la arista llega de verdad al cuerpo**: cadena verificada `manual_batch_ingestion_service.rb:197` → `submit!:73` → fila → `chunk_merger_service.rb:92,109` (se pega al **primer** chunk de la página) → `batch_results_parser_service.rb:455-470` → `append_field_records`. El flag no basta solo y el script lo sabe: `IngestionLayoutFlag` lee `ENV` directo, no el hash inyectable, y por eso `set_env!` escribe en los dos. **(4) la predicción es real y previa a toda escritura** — corre `PdfLayoutExtractor` + `TopologyEdgeDeriver` de verdad, la misma derivación que producción — pero es un **suelo**: `chunks_for_edge_count` asume 1 chunk de modelo por página y el pipeline admite varios (`chunk_p<página>_<ordinal>`), y eso no estaba declarado. **(5) `ACCOUNT_ID` no es literal en el código** — pero los comandos del propio runbook (PASO 3 y PASO 5) **no lo exportaban**, así que ambos abortaban en la primera línea. Los cuatro defectos, corregidos en el script: **(a)** `point_at_production_kb!` **pisaba** el ENV del operador con los literales de producción — un shell apuntando a staging se redirigía a producción en silencio; ahora el ENV explícito gana, los destinos resueltos se imprimen antes de escribir y se avisa cuando no son los de la Fase 7. **(b)** `ActiveJob::Base.queue_adapter = :inline` global, con un comentario que citaba un job (`TrackBedrockQueryJob`) que no está en la ruta; además, bajo adaptador inline el `set(wait:).perform_later` de `BedrockIngestionJob#perform_reenqueue` se ejecuta **inmediatamente y recursivo** si `INGESTION_REENQUEUE=true`. Sustituido por `perform_now` del único job que hace falta. **(c)** el `web_v1_metadata` no llevaba `web_manual_batch_id`, así que `mark_web_manual_batch_complete` no hacía nada y la fila del shadow se quedaba en `"parsed"` para siempre; ahora replica el metadata de `IngestManualBatchResultsJob:174-184` y el estado pasa por `"syncing"` → `"complete"`. **(d)** el sondeo del ingestion job construía un `Aws::BedrockAgent::Client.new(region:)` a pelo, que sólo autentica si las credenciales están en la cadena por defecto — mala forma de descubrir un problema de auth justo después de pagar el batch; ahora usa `IngestionStatusService`, que pasa por `AwsClientInitializer` como el resto de la app. **Y un hallazgo que NO se arregla aquí porque es código de la Fase 5: la visión no aporta nada al chunk.** `topology_for_page` (`manual_batch_ingestion_service.rb:194-198`) usa `vision.edges` y descarta `vision.components`; con las relaciones apagadas `drop_relations` devuelve `[]` (`vision_topology_extractor.rb:323-326`); el único lector de `.components` en el repo es `script/gate_b/run.rb:93`. O sea que el PASO 5 pagaría ~$5,18 de visión para indexar exactamente cero registros de T2, y el A/B compararía T1 contra T1. El script ahora lo grita en el plan previo. **Protocolo de traspaso del PASO 1: incumplido**, el mismo fallo que I-23 registró. Al empezar esta revisión, `script/shadow_ingest_v8.rb` y su test estaban **sin trackear**, no había entrada `I-NN`, y la fila de la Fase 7 en la tabla de estado seguía sin commit. Verificado tras los cambios: `bin/rails test test/scripts/shadow_ingest_v8_test.rb` **18 runs / 0 failures** (5 tests nuevos: el suelo declarado, las páginas con arista esperada, el ENV honrado, ausencia de flip del adaptador, y `web_manual_batch_id` presente) y `bin/rubocop` **0 offenses**. | **PASO 3:** el comando lleva ahora `ACCOUNT_ID`; mira `writing to:` y el aviso de destino antes de dejarlo correr. **PASO 4:** prompt reescrito — pedía `TOPOLOGY_EDGE` en los 6 chunks cuando sólo 4 páginas llevan arista (p3=2, p63, p78, p93; **p17 y p97 emiten 0**, Gate A-bis `:296,305`) y trataba el conteo como igualdad cuando es un suelo; ambas cosas habrían dado un NO-GO falso. Añadida una pregunta sobre qué aportó la visión y una recomendación de coste para el PASO 5. **PASO 5:** decide si merece la pena la visión antes de gastar los ~$5,18. **Fase 8:** `documented_components` no es evaluable todavía; la fase mide T1 y sólo T1 hasta que alguien hile los componentes al cuerpo del chunk. **Quien cierre la Fase 7:** el script y sus tests siguen sin commitear — punto 4 del Protocolo. |
