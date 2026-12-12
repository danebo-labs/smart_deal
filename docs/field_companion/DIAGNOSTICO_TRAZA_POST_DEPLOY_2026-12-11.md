# Diagnóstico de la traza posterior al deploy de `371c5238`

Fecha: 2026-12-11, 21:15–21:27 (-03). Imagen en producción: `371c5238`.
Objetivo: dejar ubicada la primera divergencia de cada problema para que se
corrija la capa responsable. Mañana 2026-12-12 hay demo con los guiones 1 y 4 de
[GUION_DEMO_CODIGOS_FALLA_2026-12-11.md](../GUION_DEMO_CODIGOS_FALLA_2026-12-11.md).

Este documento no cambia código. Las líneas citadas son de `371c5238`.

## 1. Evidencia

Exports (fuera de git):

- `tmp/pilot_exports/2026-12-11_2026-12-11_danebo-legacy/`
- `tmp/pilot_exports/2026-12-11_2026-12-11_danebo-pilot-elevator/`

Cada turno tiene su captura en `validation_captures/web-danebo-legacy/<id>/capture.json`
(los cuerpos largos están en `bodies/`).

| Caso | Turno | Captura | Mensaje del técnico |
|---|---|---|---|
| 104 legacy | 490 | `40ef5f22…` | «Tengo un Monarch Nice 3000 que quedó detenido en el piso 5 con las puertas abiertas. El display sale err42. El conserje dice que se paró andando.» |
| 104 legacy | 491 | `b3b4479d…` | «Medí en el borne de cerradura y la tensión cae al pasar por el 5. El contacto de la cerradura del piso 5 está gastado.» |
| 104 legacy | 492 | `5252fd58…` | «Cambié el contacto de la cerradora del piso 5 y hice 10 viajes sin fallas.» |
| 105 piloto | 493 | `ac91c1a9…` | «Estoy con un equipo Kone Monospace con V3-F16L. EL ascensor está bloqueada. Veo la falla 109 subcódigo 1012.» |
| 105 piloto | 494 | `0f8a70cf…` | El mismo mensaje con «V3F16L» |
| 105 piloto | 495 | `1afd637d…` | «Los dos leds están encendidos, la cabina está en el piso 3 de 6 pisos.» |
| 105 piloto | 496 | `96691643…` | «El 77U estaba trabado, lo cambié en inspección, se normalizó y quedó operativo.» |

## 2. Lo que funcionó

- **490 (Err42, T1):** el localizador eligió 211 p16. La respuesta trae la
  definición y las cuatro soluciones literales, con cita. No pidió el manual ni
  volvió a pedir marca, modelo o código.
- **491 (T2):** enlazó la medición del técnico con la primera solución del
  manual y pidió el resultado.
- **494 (KONE, T1 con «V3F16L»):** citó v3f p2 y p1, con el código y el
  subcódigo literales.
- Redacción: 8–15 s por turno. Costo atribuido: USD 0,002–0,003 por turno.

## 3. Hallazgos

Orden por impacto en la demo.

### H1. Una fila de otra falla sale como «el paso que sigue» (494 y 495)

**Síntoma.** En el caso 109/1012 la respuesta agrega:

- 494: «Condición ya reportada: Estoy con un equipo Kone Monospace con V3-F16L.»
  al inicio, y «El paso que sigue de Fault 118 — Shaft Setup es: «Reports
  minimum 61U/N overlap» [1].»
- 495: «En Fault 118 — Shaft Setup, el paso que sigue es «Reports maximum 61U/N
  overlap» [1]…»

Es contenido ajeno a la falla. Gonzalo lo marca como inaceptable.

**Primera divergencia: publicación y prompt, no el modelo.** En 494 el borrador
del generador (`companion_direct`) no trae esas frases; las agrega
`Rag::ProcedureContinuation.carry` (`app/services/bedrock_rag_service.rb:2888`).
En 495 las escribe el generador porque `ProcedureContinuation.prompt`
(`app/services/rag/companion_direct_answer.rb:225`) le ordena «Nombra ese
título y cita ese paso literal». Su razonamiento dice que la 118 es otra falla
y aun así obedece.

**Causa.** `app/services/rag/procedure_continuation.rb` trata una tabla de
códigos como un procedimiento numerado:

1. `READING` (línea 23) toma «109 subc…» y «3 de» como una lectura con unidad,
   y eso activa `carry`.
2. `next_action` (línea 214) busca la **última** fila que contiene la cita como
   subcadena. «77U/N active at same time» también está dentro de la fila 2023
   de Fault 118 («Setup stopped because 77U/N active at same time»), así que
   elige esa fila y ese encabezado.
3. Toma la primera celda (el subcódigo) como número de paso. El «paso
   siguiente» a 2023 es 6010, y luego 6011.
4. `prompt` corre en cualquier turno sin signo de pregunta, sin mirar si hay un
   procedimiento en curso.
5. «Condición ya reportada:» antepone un extracto del turno anterior
   (`missing_conditions`), aquí el del turno 493.

**Dirección del arreglo.**

- Mínimo para la demo: `ProcedureContinuation` (tanto `prompt` como `carry`) no
  corre cuando la fuente citada es un listado de fallas. La señal ya existe en
  el estado: `fault_code` conocido en el episodio o `code_focus` del
  intérprete, y la fila viene del localizador de códigos.
- De fondo: «hay un procedimiento en curso» y «el técnico reportó una lectura»
  deben salir del estado estructurado (comprobación documentada pendiente,
  `checks` con resultado), no de una regex sobre el texto. La cita debe
  coincidir con una celda entera y bajo el encabezado citado. Una tabla solo es
  un procedimiento si su primera columna numera pasos; una columna de subcódigos
  no lo es.

**Aceptación.** En 494–496 la respuesta no nombra Fault 118 ni 61U/N y no
antepone «Condición ya reportada:». Los replays de procedimientos que sí usan
esta clase (commits `0d37b988`…`21fa7502`, noviembre) siguen pasando.

### H2. El resumen de cierre del generador se descarta (492)

**Síntoma.** El técnico cierra y recibe: «En esta prueba, el técnico indicó
«Cambié el contacto…». El diagnóstico queda cerrado para las condiciones de la
prueba reportada.» Le habla de sí mismo en tercera persona y no deja un resumen
registrable. Falla la regla R-G8 del guion.

**Primera divergencia: publicación.** El borrador del generador sí traía el
resumen: medición previa, intervención, «10 viajes sin fallas», Err42 sin
reaparecer y la lista «Sin verificar». Pasó el respaldo de citas y la
publicación (`accepted: true`, `action: close`). Después
`publish_reported_trial!` (`app/services/bedrock_rag_service.rb:3002-3009` y
`3057`) reemplaza todo por la plantilla de `config/locales/rag.es.yml:48` y `:51`
y vacía las citas.

**Contexto.** La plantilla viene de `6947db16` (2026-12-03) y su comentario
explica el motivo: un borrador descartado puede reinterpretar un dictado. Esa
protección sigue siendo válida para un borrador rechazado.

**Dirección del arreglo.** Si el borrador de cierre fue aceptado, se publica el
borrador. La plantilla queda como respaldo solo cuando el borrador fue
rechazado. El resumen debe nombrar equipo, código, hallazgo, intervención,
comprobación, lo que queda sin verificar y la fuente.

**Aceptación.** En el T3 del guion 1 la respuesta trae: Monarch NICE3000,
Err42, contacto de la cerradura del piso 5 reemplazado, 10 viajes sin falla y
211 p16. No dice «el técnico indicó».

### H3. «V3-F16L» termina en «no está en la documentación» (493)

**Síntoma.** Con el designador escrito con guion, Danebo responde «Esto no está
en la documentación cargada en este turno», sin pregunta ni salida. Es falso:
el listado está indexado y confirmado en el catálogo.

**Cadena de divergencias.**

1. **Percepción.** El intérprete marca «V3-F16L» como `controller`.
   `indexed_controller` (`app/services/rag/turn_perception.rb:1652`) exige
   `catalog_normalizes?` (línea 1861), que compara `v3-f16l` con `v3f16l`
   usando `normalize_span_text` (línea 361) y da falso. El catálogo sí lo
   resuelve: `resolve_designator` une los fragmentos desde `e4c9c332`. El
   designador queda como identificador sin tipo y el hecho `controller` no se
   guarda.
2. **Búsqueda.** La consulta lleva «V3-F16L» y la búsqueda híbrida no trae
   ninguna página del v3f. En 494, con «V3F16L», trae solo v3f.
3. **Catálogo.** `DocumentIdentityScope.catalog_documents`
   (`app/services/rag/document_identity_scope.rb:1366`) recorre el YAML en
   orden y corta al llegar al límite de 3 (`FaultCodePageLocator::MAX_DOCUMENTS`).
   Se llenó con tres manuales de equipo MonoSpace («manual gestion
   instalacion», «MonoSpace 2.5 Technology Workbook Answers», «MonoSpace 2.5
   Installation Guide»). La entrada del v3f sí coincide por `joined_windows`,
   pero nunca se alcanza.
4. **Localizador.** Sin el listado entre sus documentos, eligió D1 p399 del
   manual V3F18, cuya línea de índice solo dice «código de avería». Es un falso
   positivo: el prompt pide no elegir nada si ninguna línea nombra el código.
5. **Respaldo de citas.** El generador se abstuvo bien y pidió «Si puede,
   envíeme la sección del manual del V3-F16L que trate el código 109 con
   subcódigo 1012.». `companion_claim_backing` la borró por
   `uncited_attribution`. Quedó una respuesta sin pregunta
   (`companion_followup`: `missing_followup`, `action: none`).
6. **Estado.** El identificador «V3-F16L» queda en el episodio y contamina las
   consultas siguientes y el texto de H1.

**Dirección del arreglo.**

- `catalog_normalizes?` usa la misma regla de etiqueta del catálogo
  (`DocumentIdentityCatalog.designator_label` y la comparación sin
  separadores). Un designador partido por dictado es el valor del catálogo.
- `catalog_documents` no corta en orden de archivo. En un turno de código van
  primero las entradas cuyo designador es el controlador o variador reportado y
  cuyo rol es `component`; después los manuales de equipo.
- Una petición del dato o del documento que falta no es una atribución sin
  cita. Una ausencia nunca se publica sin la pregunta que la destraba.

**Aceptación.** El mensaje del turno 493, tal cual, cita v3f p2. El episodio
guarda `controller = V3F16L`.

**Para la demo, mientras tanto:** escribir «V3F16L» a mano, sin dictarlo.

### H4. El caso KONE no cierra cuando el técnico reporta el equipo operativo (496)

**Síntoma.** «…lo cambié en inspección, se normalizó y quedó operativo.» Danebo
no cierra ni resume; pregunta si la falla reapareció. Además escribe «Con el
77U liberado», y el técnico dijo que lo cambió.

**Primera divergencia: intérprete.** Devuelve `symptom.status:
cleared_in_test` con `trial_complete: false`, y `partial` para la parte
pendiente («¿El controlador está en modo inspección?») aunque el técnico dijo
«lo cambié en inspección». El estado mantiene `q2.p2` como requerida y el
generador hace otra pregunta. En 492 «hice 10 viajes sin fallas» sí dio
`trial_complete: true`.

**Dirección del arreglo.** En la guía del intérprete: una intervención seguida
de «quedó operativo» o «se normalizó» es el resultado completo de la prueba,
salvo que el técnico declare algo pendiente. Lo que falte verificar va en el
resumen, no en otra pregunta. El criterio de Gonzalo para registrar una
resolución es la operatividad normal del equipo. En el generador: el verbo de
la intervención se conserva literal («cambié», no «liberado»).

**Aceptación.** El turno 496 cierra con resumen: equipo, 109/1012, 77U trabado
y reemplazado, normalizado en inspección, operativo, v3f p2.

### H5. El respaldo de citas borra frases correctas (490 y 494)

- **494:** «Para 109-1012, el manual indica «Inspection mode or fault
  disappears» como condición para reanudar [1].» sale por `unbacked_residue`.
  `foreign_tokens?` (`app/services/rag/companion_claim_backing.rb:551`) toma
  «109-1012» como etiqueta ajena: la fuente y el técnico escriben 109 y 1012
  por separado. Se pierde la condición de recuperación en el T1.
- **490:** «Le conviene revisar primero el contacto de la cerradura de piso y
  de cabina en el piso 5, porque es la primera comprobación del manual…» sale
  por `uncited_attribution`. La pregunta final («¿Qué encontró al revisar el
  contacto…?») queda sin la recomendación que la introduce y se lee como si el
  técnico ya lo hubiera revisado.

**Dirección del arreglo.** Una etiqueta formada por dos etiquetas que están en
la fuente no es ajena; o el generador escribe código y subcódigo como los
escribe el manual. Una recomendación que nombra el manual y repite una fila ya
citada recibe esa cita (el mecanismo `reattributed` existe). Si se borra la
frase que introduce una comprobación, la pregunta no la presupone.

### H6. «Los dos leds están encendidos» se lee como respuesta desconocida (495)

La pregunta publicada era «¿cuál de las dos señales, 77U o 77N, está activa en
este momento, o las dos?». El intérprete devolvió `state: unknown` con el
motivo «sin indicar cuáles señales». El generador lo entendió bien, pero el
estado guardó la parte como no verificada.

**Dirección del arreglo.** En `PART_REPLY_GUIDANCE`: «los dos» o «ambos» eligen
la alternativa «las dos» cuando la pregunta enumera dos elementos; el indicador
de una señal nombrada en la pregunta se refiere a esa señal.

### H7. Conocidos, no son para esta noche

- **No llega evidencia del manual del equipo.** Ni el 208 (X25–X27, 110 VAC,
  F5-37…39) ni el KONE 110 (LED 77:U y 77:N). Por eso en 495 Danebo no concluye
  que en el piso 3 ninguna señal debería estar activa. Es el residual ya
  registrado en `docs/evidence/field_companion_fault_code_evidence_2026-12-11/replays.json`:
  pide términos por página más ricos en la ingesta.
- **Nivel 5A ausente en 490.** 211 p4 se recuperó y se aceptó, pero quedó fuera
  de las 11 fuentes del generador.
- **Ruido en las fuentes.** En el caso Monarch entran como fuentes numeradas
  cuatro marcadores de 81–109 caracteres de documentos de solo referencia
  (filas 6, 8, 10 y 11). El localizador agregó 211 p15 sin que la nombre el
  código.
- **Segunda llamada al intérprete** por `invalid_fault_evidence_span` en 494 y
  496. Suma latencia.

## 4. Orden sugerido

1. **H1** y **H2**: son los que se ven en los dos guiones de la demo.
2. **H4**: cierre del guion KONE.
3. **H3**: tiene rodeo para la demo (escribir «V3F16L»), pero es una falsa
   ausencia real con dictado.
4. **H5**, **H6**.
5. **H7** después de la demo.

## 5. Cómo validar

Método del proyecto: runner en vivo primero, pruebas offline al final.

1. Línea base en vivo con Haiku sobre estos siete turnos. Punto de partida:
   `script/field_companion/run_fault_code_evidence_replay.rb` y
   `test/support/field_fault_code_evidence_replay.rb`. Agregar el turno 493
   («V3-F16L») y los cierres 492 y 496, que hoy no exigen resumen.
2. Corregir la capa indicada en cada hallazgo y repetir el mismo guion.
3. Repetir los replays acumulados (pausas, referencias inaccesibles, memoria,
   identidad, códigos de falla, traza piloto).
4. Pruebas offline focalizadas, suite completa y comparación contra la base.

Antes de leer un replay en vivo como falla de producto, buscar
`BadRequestError` en `log/test.log`: el saldo de Anthropic se agotó dos veces.

## 6. Límites de diseño que aplican

- Las correcciones de comprensión van en el intérprete (prompt, esquema,
  contexto), no en regex ni listas de palabras sobre su salida.
- Nada que funcione para un solo manual.
- Códigos, lecturas y unidades se conservan literales.
- Cada decisión queda trazable en `ValidationCapture`.
