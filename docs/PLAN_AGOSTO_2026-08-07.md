# Danebo — Plan de Agosto (2026-08-07)

**Estado: CERRADO (3 de septiembre de 2026).** Ventana ejecutada. La operación viva pasa a [PLAN_SEPTIEMBRE_2026.md](PLAN_SEPTIEMBRE_2026.md). Este documento queda como evidencia de la ventana del viaje; no se reabre ni se planifica trabajo nuevo aquí.
**Reemplaza:** `PLAN_AGOSTO_2026-08-06.md` (retirado del repositorio; consultar el historial de git).
**Ventana de este documento:** viernes 7 de agosto → viernes 4 de septiembre de 2026 (regreso del viaje y reentrada).
**Convención:** solo días hábiles. Los fines de semana no se planifican.

### Cierre — veredicto al 3 de septiembre

| Criterio de éxito (§9) | Resultado |
|---|---|
| 1. Manuales de Gonzalo cargados y consultables | **Cumplido.** Ingesta cerrada 24-ago en `danebo-pilot-elevator` (account 3); ver [INGESTA_PILOTO_GONZALO_2026-08-20.md](INGESTA_PILOTO_GONZALO_2026-08-20.md) |
| 2. Fecha de almuerzo en calendario | **Pendiente → septiembre.** Él confirmó el almuerzo; falta anclar día/hora (mar 8 / mié 9) |
| 3. Dato de volumen real (ingenieros Gonzalo o Venezuela) | **Parcial / no cerrado.** Corpus listo; nombres de ingenieros de Gonzalo no llegaron. Jesús sí usó la app (ver abajo) |
| 4. ≥2 de 4 contactos respondieron mercado | **1 de 4 (Daniel).** Abel y Jesús no calibraron pricing por mensaje. La decisión de precio de septiembre no espera: usa la banda de Daniel y cierra el margen en el almuerzo |
| 5. Pago del viaje calzado contra depósito | **Fuera de alcance de este cierre documental** — verificar en caja si quedó hecho |

**Lo que llegó después del estado del 11 de agosto y cambia el handoff:**

1. **Gonzalo entregó los manuales.** Corpus de seis marcas ingerido; el tripwire "¿llegan los archivos?" se cierra a favor. Lo que **no** llegó: nombres de ingenieros/técnicos para cuentas atribuibles.
2. **Jesús accedió a la aplicación, hizo un par de consultas y no encontró respuestas útiles.** Después entregó sus propios manuales —ingesta cerrada 31-ago en `danebo-legacy` (account 1); ver [INGESTA_PILOTO_JESUS_2026-08-31.md](INGESTA_PILOTO_JESUS_2026-08-31.md). Eso es señal de producto (precisión / cobertura del corpus), no de pricing: entra al triage de la primera semana de septiembre y a la batería de generalización ([PLAN_SEPTIEMBRE_2026.md](PLAN_SEPTIEMBRE_2026.md) §5.3).
3. **Pregunta de margen de Gonzalo** y **acceso de sus ingenieros** siguen abiertos → almuerzo de septiembre.

**Veredicto de la ventana:** exitosa en el entregable que más importaba para el track operativo (corpus Gonzalo). Pricing quedó habilitado por Daniel, no por el conteo de cuatro fuentes. Lo que la ventana no cerró —almuerzo, margen, usuarios de Gonzalo, verificación Abel/Jesús, Venezuela— es trabajo de septiembre, no deuda de reabrir agosto.

**Qué cambia respecto del plan del 6 de agosto:**

1. **Se acota la ventana.** El documento anterior estiraba agosto hasta el 31 de diciembre. Septiembre pasa a tener su propio documento ([PLAN_SEPTIEMBRE_2026.md](PLAN_SEPTIEMBRE_2026.md)) y octubre–diciembre viven en la escalera del [Plan General](PLAN_GENERAL_2026-09-03.md), sección 14. Este documento cubre solo lo que se ejecuta antes de volver del viaje.
2. **Presupuesto de viaje cerrado con cifras reales y en la moneda correcta**: el control de gastos está en **euros**, no en dólares, y el saldo comprometido de EUR 3.500 ya está descontado del runway. Se agrega cómo se paga y contra qué se calza (sección 5).
3. **La brecha de caja de CLP 8.000.000 se cierra**: era un error de cálculo por no contar el burn mensual como salida legítima. Queda un chequeo de calce del depósito a 30 días antes del 11 de agosto (sección 4.3).
4. **El café del 10 de agosto deja de ser el ancla del plan.** No está confirmado, hay hora con el dentista ese día y la disponibilidad de Gonzalo es desconocida. El track pasa a ser asincrónico y el entregable se redefine: no es la reunión, son los manuales. Ver sección 3.
5. **Entra una pregunta de mercado** —el ratio equipos/técnico— porque es la variable que decide la unidad de cobro y no puede esperar hasta el almuerzo de septiembre.
6. **Se explicita el plan B**: nada de lo que se ejecuta en esta ventana depende de que Gonzalo avance a socio.
7. **Actualización del 8 de agosto — cambio de estrategia con los cuatro contactos.** Abel, Daniel y Jesús no son candidatos a piloto (conversión 0%, ver la matriz). Pasan a ser fuentes de calibración de pricing: cada uno recibe el lunes 10 una pregunta indirecta sobre el mercado, no un pedido de piloto ni de demo. Ver sección 3, reescrita completa.
8. **Segunda actualización del 8 de agosto — cómo se leen las respuestas.** Los cuatro mensajes no cambian; lo que se agrega es la preparación para interpretar lo que vuelva. Tres piezas nuevas: el protocolo privado de lectura de la respuesta de margen de Gonzalo (sección 3.2.1), la prohibición de anclarlo con estimados propios (sección 3.2.2 y gate de la sección 8), y la técnica de rescate con estimado desviado, autorizada solo con Abel, Daniel y Jesús (sección 3.7). Se agrega además el flag de telemetría que condiciona todo el análisis posterior del piloto (sección 2.2).
9. **Actualización del 11 de agosto — respuesta de Gonzalo al mensaje del lunes 10.** Intención operativa confirmada por escrito: está armando biblioteca de manuales ("me van a pasar todo"), ofreció la app a un par de ingenieros para que saquen conclusiones, pide que Danebo cargue el software, y confirma almuerzo a la vuelta. **Pendiente:** el envío de los archivos y los nombres. **No respondió** la pregunta de margen. Lectura completa en sección 3.2.3; el follow-up del viaje se reescribe en 3.8.
10. **Segunda actualización del 11 de agosto — respuesta de Daniel, y es la primera que cambia el modelo de pricing.** Respondió por audio, con textura y sin repreguntas: el precio de la mantención **no está estandarizado** y sus drivers son número de paradas, zona y acceso, con la negociación mandada por los administradores de edificio; dio espontáneamente un rango de CLP 80.000–150.000; y aportó, sin que se le preguntara, el hallazgo que corrige un supuesto propio — **la utilidad del mantenedor está en los correctivos y repuestos, no en la tarifa mensual**, que además arrastra visitas por falla ilimitadas y guardia 24/7. Lectura completa en sección 3.3.1. Consecuencias: se revisa el protocolo de lectura de Gonzalo (3.2.1), se declara gastado el rescate con estimado desviado para él (3.7), se reasigna el segundo toque (3.8) y entra un gate nuevo de encuadre comercial (sección 8). El desarrollo de pricing está en [PRICING_Y_MERCADO_2026-08-07.md](PRICING_Y_MERCADO_2026-08-07.md), secciones 4.1, 4.2 y 9.1.
11. **Tercera actualización del 11 de agosto — dos audios más del mismo contacto, y el segundo desbloquea la decisión de precio.** El primero llegó **sin pedirlo** y matizó el hallazgo anterior: la mantención sí es rentable, pero no lo sería sin las reparaciones, y su función es retener al cliente; aparece un tercer tramo de ingreso —**las modernizaciones son "lo jugoso"**— y el stack de costo fijo completo (sección 3.3.3). El segundo respondió el toque de rutina: **3 a 4 mantenciones diarias**, de donde se **deriva** una banda de **60–84 equipos por técnico**, y **100–150 equipos** de cartera en una mantenedora mediana (sección 3.3.4). Con eso el ratio equipos/técnico deja de bloquear el precio de septiembre, y Abel y Jesús bajan de fuente necesaria a verificación. **Trae además el hallazgo de posicionamiento más fuerte del registro:** el técnico de mantención es hoy el eslabón de menor conocimiento, y por decisión de costo del empleador. **Y una regla de método que queda escrita:** cada afirmación se marca como dato de campo, derivación, especulación declarada por la fuente o razonamiento propio, y **la afirmación heredada de que este contacto trabaja con varias empresas sigue sin verificar** (sección 3.3), así que la banda del ratio se usa para decidir internamente y no se cita como dato de mercado.

**Estado al 11 de agosto:** **una demo ejecutada y con telemetría cargada** —Gonzalo, 6 de agosto—; **cuatro mensajes de calibración enviados y dos respondidos**: Gonzalo con compromiso operativo (manuales + ingenieros) y almuerzo confirmado en principio pero sin margen, y **Daniel con tres audios en un día** —la respuesta a la pregunta de calibración, una ampliación no solicitada y la respuesta al segundo toque— que aportan el precio, la estructura de costos, la escalera de ingreso, la rutina diaria y el tamaño de cartera; **cero pilotos activos** y **cero manuales recibidos todavía**. El producto funciona y hay ocho entrevistas completadas detrás. Ver [MATRIZ_DEMOS_PILOTOS_2026-08-07.md](MATRIZ_DEMOS_PILOTOS_2026-08-07.md).

---

## 1. Calendario de la ventana

Solo días hábiles. Los fines de semana no se planifican ni se cuentan como capacidad, en este ni en ningún otro documento de planificación de Danebo.

| Fecha | Fase | Carga de trabajo |
|---|---|---|
| **Viernes 7 de agosto** | Bloqueante de idioma | Alta, foco único |
| **Lunes 10 de agosto** | **Mensajes de calibración de pricing a los cuatro contactos** (sección 3). Handoff de pendientes antes del viaje | Media — **ejecutado**; respondieron Gonzalo (sección 3.2.3) y Daniel (sección 3.3.1) |
| Martes 11 de agosto – miércoles 2 de septiembre | Viaje. Cero desarrollo. **Manuales Gonzalo ingeridos (24-ago)**; **manuales Jesús ingeridos (31-ago)**; Jesús usó la app sin respuestas útiles; ingenieros Gonzalo y Venezuela sin cierre | Mínima, asincrónica — **ejecutado en corpus** |
| Jueves 3 – viernes 4 de septiembre | Regreso y reentrada. **Ventana cerrada.** Operación → Plan de Septiembre | Cero |

**El lunes 10 tiene una tarea concreta y medible:** enviar los cuatro mensajes de calibración de mercado que cierran los supuestos del modelo de pricing. No es un día colchón: es el último día antes del viaje para extraer información que no puede esperar a septiembre.

El mes de construcción arranca el **lunes 7 de septiembre**, no el 4. El regreso es el jueves 3 después de tres semanas de viaje, y los primeros días son de jet lag: la productividad no alcanza para implementación sostenida y planificarla sería planificar una capacidad inexistente. Ver [PLAN_SEPTIEMBRE_2026.md](PLAN_SEPTIEMBRE_2026.md), sección 1.

### 1.1 Qué cambia al no haber café, y por qué cambia poco

El café nunca fue el entregable. **El entregable son los manuales**, y un manual no necesita una reunión: necesita un enlace. Todo lo que el café iba a resolver se resuelve de forma asincrónica:

| Objetivo del café | Cómo se resuelve sin reunión |
|---|---|
| Recibir los manuales | Enlace de Drive o archivos por WhatsApp |
| Crear cuentas para él y 2–3 técnicos | Se crean remotamente y se envían las credenciales |
| Entregar el guion de prueba | Tres líneas por mensaje |
| Ofrecer el NDA | Se adjunta al mismo mensaje |
| Cerrar fecha del almuerzo de septiembre | Se acuerda por mensaje |
| Pregunta del ratio equipos/técnico | Se responde de memoria; sirve igual por texto |

**Lo único que realmente exige presencia es la conversación de participación**, y esa siempre fue del almuerzo de septiembre, no de un café de 30 minutos antes de un viaje.

**El viaje absorbe el retraso a costo cero.** Del 11 de agosto al 2 de septiembre no hay desarrollo de todas formas, así que si los manuales llegan el 20 de agosto no se pierde nada: se cargan —cargar un manual es ingesta, no desarrollo— y quedan listos para septiembre. Lo único que se pierde si llegan tarde es que sus técnicos alcancen a probar durante el viaje, es decir el primer dato de volumen real. Es un costo acotado y no bloquea el mes de construcción.

### 1.2 Lo que no se hace: perseguir la reunión

No se insiste dos veces por un café antes de un viaje. Pedir una reunión que el otro no confirma invierte la dinámica: convierte al fundador en el que persigue y al contacto en el que concede, justo con la persona con la que más importa no quedar en esa posición.

La conducta correcta es la inversa: **dejar el camino sin reunión más fácil que el camino con reunión.** Un mensaje del tipo "si te acomoda el lunes, buenísimo; si no, mándame los manuales por acá y yo voy avanzando" no pide nada, no presiona, y hace que entregar los manuales sea el camino de menor esfuerzo para él.

---

## 2. Viernes 7 de agosto — el bloqueante y nada más

### 2.1 Bloqueante P0: idioma español por defecto

En la demo del 6 de agosto, la lectura de la consola URM de Otis salió en inglés y Gonzalo lo notó explícitamente. Es el único trabajo de ingeniería que tiene prioridad absoluta hoy.

**Gate:** **no se entrega acceso a los ingenieros/técnicos de Gonzalo mientras la respuesta por defecto no esté en español.** Entregar una herramienta que responde en inglés es la forma más rápida de quemar el único canal de acceso a usuarios reales que existe.

Los manuales pueden llegar cualquier día del viaje (compromiso escrito el 11 ago) y las cuentas hay que poder entregarlas en ese momento, sin una ventana de corrección por delante. Se cierra hoy justamente para que el acceso remoto no dependa de nada.

Esto es aplicación directa del gate heredado de julio y agosto: no ampliar usuarios con un fallo conocido sin resolver.

### 2.2 Kit de entrega remota, listo antes del viaje

El café no es requisito, pero sí lo es tener todo empaquetado para entregarlo por mensaje desde cualquier lugar:

- NDA de una página, en PDF, listo para adjuntar.
- Guion de prueba de tres líneas para los técnicos: qué probar y cómo reportar. Audio de WhatsApp basta; cero fricción para alguien con guantes.
- Cuentas creables en minutos y credenciales enviables por mensaje.
- Un procedimiento propio de ingesta de manuales que se pueda ejecutar desde un notebook en un hotel, sin ambiente de desarrollo completo.
- **`PILOT_AUDIT_CAPTURE=true` confirmado en el deploy vigente** antes de entregar la primera credencial.

El penúltimo punto es el que suele olvidarse y el que decide si el track avanza durante el viaje o se congela hasta septiembre.

**Por qué el flag es un gate y no un detalle.** Es lo que hace que cada interacción emita una línea `[PILOT_AUDIT]` con pregunta completa, respuesta completa y citas, más una línea por chunk recuperado. Sin él solo sobreviven los 300 caracteres truncados de `[RAG_QUALITY]`, y el análisis posterior de utilidad —el insumo de la entrevista con los técnicos y de la batería de generalización de septiembre— se queda sin materia prima que no se puede reconstruir después. Está en `true` en `config/deploy.yml`; el riesgo es que ese archivo está en `.gitignore`, así que se agregó al `.example` con su advertencia de privacidad para que no se pierda al reconstruirlo. **Además, los logs rotan y `kamal deploy` reemplaza los contenedores: hay que exportar durante el viaje, no al volver**, con el procedimiento de `bin/pilot_metrics --with-questions` ([METRICS.md](METRICS.md)). La pregunta queda en base de datos para siempre; la respuesta completa vive solo en el log.

### 2.3 Handoff previo al viaje

Cierre de bloqueos críticos conocidos y continuidad mínima. Nada de desarrollo nuevo. La regla heredada es explícita: no convertir el viaje en una etapa de desarrollo intensivo, y para eso hay que dejar el sistema en un estado que no requiera atención.

---

## 3. Lunes 10 de agosto — mensajes de calibración de pricing

**Cambio de estrategia respecto al plan anterior.** Los cuatro contactos de entrevistas (Gonzalo, Abel, Daniel, Jesús) no son candidatos a piloto: la conversión de "sí" a demo ejecutada es 25% y a piloto activo es 0%. Pero **son fuentes de primera línea para calibrar el modelo de pricing**, porque viven el rubro todos los días y vienen de cuatro empresas de tamaños distintos.

Las cinco transcripciones de entrevistas fueron analizadas el 8 de agosto y el hallazgo es claro: **ninguna contiene cifras de precios, sueldos, márgenes ni equipos por técnico**. Toda la aritmética del documento de pricing (§5 tensión del ratio, §9 tabla de resistencia, §10 escalera de rentabilidad) está construida sobre supuestos. Estas cuatro respuestas serían la primera fuente de campo real.

### 3.1 La estrategia: preguntas indirectas, no directas

Las preguntas directas ("¿cuánto ganas?", "¿cuál es tu margen?") generan resistencia y nadie las responde. El enfoque correcto es **preguntar opinión experta sobre el mercado**: la gente responde opiniones con facilidad, y al dar la opinión suelta los datos como contexto.

| Pregunta directa | Pregunta indirecta |
|---|---|
| "¿Qué porcentaje de margen queda?" | "¿Qué tan apretados están los márgenes en el rubro?" |
| "¿Cuánto se cobra por mantención?" | "¿Está estandarizado el rango o hay mucha variabilidad?" |
| "¿Cuántos equipos y técnicos tienen?" | "¿Cómo se distribuye la carga — cartera fija o rotación?" |

### 3.2 Gonzalo — colaboración operativa y margen, sin condicionar la negociación de sociedad (mensaje completo)

**Corrección del 8 de agosto sobre la primera versión de este mensaje.** La versión original mezclaba tres cosas que no deben ir juntas antes del almuerzo de septiembre: valoraba explícitamente su aporte ("tu input comercial me está siendo muy valioso"), declaraba interés unilateral en la sociedad ("sigo interesado") y nombraba el objeto de la negociación ("colaboración estructurada") — las tres suben el precio de Gonzalo antes de negociar y violan el gate de no comprometer estructura de sociedad antes del almuerzo presencial (Plan General, sección 9.3). Al mismo tiempo, posponer todo a septiembre sin pedir nada ahora desperdicia las tres semanas del viaje, que son la mejor ventana para cargar manuales y que sus técnicos prueben sin desarrollo en curso.

**La solución es separable:** se pide colaboración operativa concreta (manuales, acceso a técnicos) sin tocar la conversación de sociedad. El viaje se usa como razón para actuar ahora, no como excusa para no verse.

> Hola Gonzalo, mañana salgo de viaje y vuelvo a principios de septiembre.
>
> Justo por eso te escribo: estas tres semanas no voy a estar desarrollando, así que es la mejor ventana para cargar los manuales y que tus técnicos prueben sin que yo ande cambiando cosas de por medio. Si me mandas los documentos por acá o por Drive los voy cargando desde donde esté, y si me pasas los nombres de los dos o tres técnicos, yo les creo las cuentas y les mando los accesos directo. De su parte no requiere nada más que usarlo cuando les toque una falla.
>
> Estos días no te voy a responder de inmediato, pero voy leyendo.
>
> Y aprovecho una consulta de mercado, que tú manejas y yo no: ¿qué tan apretados están los márgenes de mantención hoy en el rubro? Lo pregunto porque estoy viendo cuánto espacio real hay para que una herramienta nueva entre como costo adicional. Solo tu lectura general, no necesito números de nadie.

**Por qué funciona cada parte:**

- **"Justo por eso te escribo"** convierte el viaje en el argumento a favor de actuar ahora, no en una disculpa por no poder juntarse.
- **El pedido está desmenuzado al mínimo esfuerzo suyo:** mandar un link, pasar dos o tres nombres. Tú creas las cuentas y cargas los manuales. La frase "de su parte no requiere nada más que usarlo cuando les toque una falla" desactiva la objeción que mata los pilotos — que sus técnicos tengan que dedicar tiempo extra.
- **No se menciona sociedad, colaboración estructurada ni el valor de su aporte.** Si el track operativo avanza, la conversación de septiembre se da sola desde una posición donde no regalaste apalancamiento; si no avanza, esa reunión no valía la pena de todas formas.
- **La pregunta de mercado se pide como opinión, no como dato propio.** Él puede responder "están apretados, queda un 15-20%" o "hay espacio, el problema no es el margen sino X" — cualquiera de las dos da la información que se necesita sin que sienta que revela datos de su empresa.

**Qué resuelve la pregunta de margen:** el supuesto de CLP 40.000 de margen por equipo del documento de pricing (§5, tabla de resistencia) del que depende todo el argumento de "CLP 1.000 es solo 0,45%–1,25%".

**Criterio de lectura de su respuesta — se definió antes de enviar el mensaje, para no interpretar con optimismo después:**

| Lo que hace Gonzalo | Qué significa | Qué se hace |
|---|---|---|
| Manda manuales y nombres de técnicos | Colaboración real. Es el único escenario que justifica seguirlo como track primario | Se sigue invirtiendo. El almuerzo de septiembre vale |
| Responde la pregunta de mercado pero no manda nada | Interés intelectual, no compromiso operativo. Sirve como asesor informal, no como canal de piloto | Se baja prioridad. El outbound MINVU se adelanta a septiembre |
| Manda manuales pero no da acceso a técnicos | Ayuda con lo que no le cuesta nada; los técnicos son de la empresa y ahí hay un límite político que no controla | Track parcial: se gana corpus, no usuarios. Se buscan usuarios por otro lado |
| Silencio total en las tres semanas | La demo generó entusiasmo, no intención | Se reclasifica. Carlos Schwartz y el registro MINVU pasan a primer plano |

**El punto clave:** los cuatro escenarios son informativos y ninguno deja peor que hoy. Por eso este mensaje funciona como diagnóstico del track Gonzalo y no solo como pedido, y por eso no hace falta prometerle nada de sociedad para enviarlo.

#### 3.2.3 Respuesta recibida (≈10–11 de agosto) — lectura contra la tabla

Gonzalo respondió al mensaje del lunes. **Texto literal, transcrito del audio y verificado contra el original** —la primera versión de esta sección lo parafraseaba y el cotejo confirmó que el parafraseo era fiel, así que ninguna lectura de abajo cambia:

> Hola Giri, ¿cómo estáis? Un gusto en saludarte. Bueno, primero que nada desearte un buen viaje, que salga todo bien y que se logren ahí los objetivos.
>
> Por aquí me estoy consiguiendo ya la una buena biblioteca de manuales, me van a pasar todo. Y también ofrecí la aplicación a un par de ingenieros para que la podamos ir probando y que ellos saquen las conclusiones. Así que prefiero que tú la cargues no más, que tú veáis el tema del software, estoy pendiente de mandarte los manuales y cuando tú me diis el visto bueno, lo podemos hacer las pruebas con un par de ingenieros acá en la en la empresa. Eso.
>
> Y ahí a la vuelta también almorzamos y conversamos lo que quedamos. Te mando un abrazo, cuídate.

**Dos detalles del texto literal que la paráfrasis no dejaba ver, y ninguno cambia la clasificación:** "estoy pendiente de mandarte los manuales" es él mismo poniéndose el pendiente, lo que hace que el recordatorio de la semana 1 sea un recordatorio de algo que él ya declaró, no una insistencia; y "conversamos lo que quedamos" confirma que la conversación de septiembre está en su cabeza como continuación de un tema ya abierto, sin que se haya pronunciado la palabra que no se pronuncia.

**Clasificación:** no encaja limpio en una sola fila — es **compromiso operativo confirmado, entrega aún pendiente**. Más cerca de "colaboración real" que de las tres filas negativas, pero el tripwire de la primera semana de viaje (¿llegan los archivos?) sigue abierto.

| Elemento pedido | Estado al 11 ago | Lectura |
|---|---|---|
| Manuales | Comprometidos por escrito; biblioteca en construcción; **aún no enviados** | Señal fuerte de intención. El entregable sigue siendo el enlace/archivo, no la promesa |
| Acceso a usuarios | Ofreció **un par de ingenieros** (no "técnicos de terreno" con nombres) | Mejor que silencio. Matiz: ingenieros pueden validar conclusiones técnicas; no sustituyen del todo uso en terreno con guantes. Secuencia que él fijó: manuals → visto bueno de Danebo → pruebas en la empresa |
| Carga de software | Explicitó que **Danebo carga**, él no | Alineado con el mensaje enviado. Reduce fricción de su lado |
| Almuerzo de septiembre | Confirmado en principio ("a la vuelta también almorzamos") | Primera señal del tripwire de fecha: el "sí" ya está; falta día/hora en calendario |
| Pregunta de margen | **Sin respuesta** | No es rechazo: priorizó lo operativo. La pregunta queda abierta para el almuerzo (o un follow-up corto solo si él reabre el hilo de mercado). No se insiste por mensaje durante el viaje |

**Qué se hace ahora (orden):**

1. **No perseguir reunión ni insistir en margen.** El mensaje ya hizo su trabajo diagnóstico.
2. **Esperar los manuales.** Si no llegan en la primera semana hábil del viaje (17–21 ago), un recordatorio suave de una línea — no un segundo pitch.
3. **Al recibirlos:** ingesta remota con el kit de la sección 2.2 (`PILOT_AUDIT_CAPTURE=true`, español por defecto, cuentas propias por usuario). Avisar visto bueno. Pedir nombres/correos de los dos ingenieros si no vinieron con los archivos.
4. **No inventar usuarios ni entregar acceso genérico** antes de tener nombres: la telemetría tiene que ser atribuible.
5. **Almuerzo:** la semana 2 del viaje pasa de "confirmar si hay almuerzo" a "proponer martes 8 o miércoles 9 de septiembre" (ver Plan de Septiembre, sección 7).

#### 3.2.1 Protocolo privado de lectura de la respuesta de margen

**Riesgo identificado el 8 de agosto:** Gonzalo tiene un incentivo real para sombrear el margen hacia abajo. Si está evaluando un rol comercial, un "los márgenes están apretadísimos, queda un 5%" empuja a fijar un precio mínimo y le deja más espacio de markup, o refuerza la narrativa de "sin mí no vendes esto". No necesita ser deliberado: la gente sombrea números hacia donde le conviene.

**Por qué el mensaje no cambia por eso.** El precio no depende de su respuesta: el piso viene del COGS medido ([SAAS_COST_MODEL_2026-06-12.md](SAAS_COST_MODEL_2026-06-12.md)) y el encuadre de venta es un porcentaje sobre la **facturación** del cliente, que es verificable públicamente, no sobre su margen, que no lo es. La pregunta de margen calibra la resistencia esperable en la venta, no fija el precio. Si miente, el error queda en el pitch, no en el modelo de negocio. El riesgo no se resuelve cambiando la pregunta: se resuelve cambiando cómo se lee la respuesta, y eso es interno.

| Paso | Cómo se ejecuta |
|---|---|
| 1. Chequeo aritmético | Su cifra se contrasta contra facturación pública (CLP 80.000–220.000/equipo/mes) menos costo laboral conocido. Servilleta: 100 equipos a CLP 100.000 son CLP 10M/mes de facturación; dos o tres técnicos con cargas cuestan CLP 3–5M. **Corregido el 11 de agosto: este paso ya no funciona como detector de mentira** — ver abajo |
| 2. Triangulación | **Disponible desde el 11 de agosto.** Se contrasta contra la respuesta de Daniel (sección 3.3.1), que no tiene ningún interés en juego. Con un límite: él declaró baja confianza en precios y demostró alta en operación, así que triangula **estructura de costos**, no porcentaje de margen |
| 3. Señal cualitativa | Respuesta con textura ("depende del edificio, de la región, de contrato público o privado") = asesoría genuina. Número único, bajo y sin matices = negociación anticipada. **Textura esperada ahora que se conoce el terreno:** paradas, zona, guardia nocturna, revisitas dentro de la tarifa, peso de los correctivos. Un margen bajo *explicado* por esos factores es asesoría; un margen bajo sin explicación es posición negociadora |
| 4. Si parece estratégico, se anota y no se debate | No se corrige ni se discute la cifra. Es un dato sobre cómo va a negociar en septiembre, y vale más si él no sabe que está registrado |

**Corrección importante del paso 1, y hay que aceptarla aunque incomode.** La versión anterior declaraba implausible un margen del 5% sobre la mantención. La respuesta de Daniel del 11 de agosto explica exactamente adónde se va ese dinero: la tarifa mensual cubre nómina, visitas por falla ilimitadas —"el técnico tiene que ir cinco veces para allá y eso entra dentro de la mantención"— y guardia nocturna para atrapamientos y emergencias, con desplazamiento y estacionamiento pagados en las zonas más caras. **Un margen delgado en la línea de mantención pasó de implausible a plausible**, así que si Gonzalo dice "están apretadísimos" eso ya no es señal de que esté sombreando: coincide con una fuente neutral.

Lo que sí sigue siendo detectable, y es más fino: **la afirmación de que el negocio completo no deja utilidad.** La misma fuente neutral dice que la deja, y dice dónde: correctivos, repuestos, cambio de piola, motor y botones. Entonces el chequeo se reformula así:

| Lo que diga Gonzalo | Lectura |
|---|---|
| "La mantención deja poco, la plata está en los correctivos" | Coincide con campo. Es asesoría genuina y sube su credibilidad como fuente |
| "Los márgenes están apretados" sin más detalle | Ambiguo y ya no acusable. Se pide textura una vez, sin ofrecer números propios |
| "Este negocio no es rentable" o "sin mí no hay margen para pagar nada" | **Contradice campo.** No se debate: se anota como posición negociadora de cara a septiembre |

Una cifra que no cuadra **también es información útil**: no dice cuál es el margen del rubro, dice cómo va a negociar en septiembre.

#### 3.2.2 No se le lanza un estimado propio para que confirme o corrija

La técnica de lanzar un número para que la contraparte lo confirme o lo corrija es legítima, pero exige una condición: **que el otro no tenga incentivo para distorsionar la corrección.** Gonzalo no la cumple, y con él el intercambio es desfavorable en tres frentes:

- **Le entrega el punto de referencia exacto.** Hoy, para sombrear el margen, tiene que adivinar dónde está parado Danebo. Un "yo estimo que queda un 30–35%" le dice qué creencia mover y cuánto. El anclaje ayuda con fuentes neutrales y perjudica con alguien que evalúa un rol comercial en el negocio.
- **El pago es asimétrico.** La pregunta abierta entrega la distribución completa (rangos, matices, de qué depende). La de confirmar/rechazar entrega un bit, y es justo el bit corruptible: se gana poco si se acierta, y si se falla se mostró el nivel de ignorancia justo antes de negociar.
- **Son dos interacciones de relación.** No hay base para distinguir una corrección honesta de una estratégica. Con un asesor de años la técnica es eficiente; en fase de evaluación mutua es información unilateral fluyendo en la dirección equivocada.

También hay un problema de encuadre: querer "mostrarle que se está estimando bien" es buscar su validación. La credibilidad ante un comercial no se construye mostrándole estimaciones de *su* mercado — se construye con lo que ya vio en la demo. En su terreno, la posición fuerte es la del que pregunta bien, no la del que demuestra que ya sabe.

**Secuencia correcta con él el lunes:** pregunta abierta tal como está en el mensaje → si responde con textura, el dato está listo → si responde vago, el follow-up pide más textura (*"¿y eso cambia mucho entre un edificio grande y uno chico?"*), nunca revela el número propio → la cifra se valida en privado contra la aritmética y contra Daniel.

**Regla general:** antes de una negociación, los estimados propios son parte de la posición negociadora. No se muestran para obtener validación; se contrastan en silencio contra fuentes que no tienen nada en juego. La excepción es el almuerzo de septiembre y solo después de que el precio esté decidido internamente, y ahí el formato aprobado es presentar la estructura sin la cifra ("he visto tres formas de cobrar esto: por técnico, por equipo, por informe — ¿cuál crees que tu mercado aceptaría?").

### 3.3 Daniel — tarifas y estructura de facturación

Es contratista independiente; hablar de tarifas con él es natural porque las ve desde el terreno.

> **Afirmación heredada y no verificada, registrada el 11 de agosto.** El mensaje que sigue afirma que "trabaja con varias empresas". Eso viene del registro de entrevistas, **no de una declaración suya**: en sus dos audios del 11 de agosto no lo dice ni lo desmiente. Sobrevivió una exposición sin corrección —se le dijo de frente y contestó normalmente, corrigiendo otras cosas del encuadre— lo que la vuelve plausible, pero eso es corroboración débil y no confirmación. **Importa porque es la premisa que sostiene tratarlo como el mejor punto de vista disponible para el ratio equipos/técnico.** Sin verificar, su respuesta vale como la rutina de un contratista senior y no como lectura cruzada del rubro, y el ratio de campo sigue dependiendo de Abel o Jesús. La pregunta de tamaño de cartera del segundo toque (sección 3.8) está redactada para que la respuesta lo confirme o lo descarte sin preguntarlo de frente.

> Oye Daniel, una consulta de mercado que tú ves desde adentro porque trabajas con varias empresas: ¿cómo es la estructura típica de facturación al edificio? ¿Van por equipo o es un monto global por contrato? Y si hay mucha variabilidad de precios entre empresas o está más o menos estandarizado el rango.
>
> Lo de la demo sigue en pie cuando tengas un rato, sin apuro.

**Por qué funciona:** se pregunta estructura y variabilidad, no "cuánto cobran". Si hay estandarización él va a decir el rango ("todos cobran entre X e Y"); si hay variabilidad va a explicar por qué.

**Qué resuelve:** valida el rango CLP 80.000–220.000 que hoy viene de Habitissimo (§4), y decide si el Modelo C (por equipo) habla el idioma de facturación que el cliente ya usa.

#### 3.3.1 Respuesta recibida (11 de agosto) — la primera que cambia el modelo

Respondió por audio, largo, sin repreguntas y sin que hubiera que recurrir al rescate de la sección 3.7. **Es la respuesta de mayor valor de las cuatro**, y lo es por una razón que no estaba prevista: contestó lo que se le preguntó y además explicó de dónde sale la utilidad del cliente, que era la pregunta reservada para Gonzalo.

**Lo que respondió, contra lo que se le preguntó:**

| Se preguntó | Respondió | Estado del supuesto |
|---|---|---|
| ¿Por equipo o monto global por contrato? | **Por equipo**, con precio construido sobre atributos: "yo te cobro 100.000 por el ascensor" | **Cerrado.** El Modelo C habla el idioma de facturación que el cliente ya usa |
| ¿Variabilidad o rango estandarizado? | **No estandarizado**, y los drivers son deterministas: número de paradas (5 contra 20 no se cobran igual), zona (Lo Barnechea, Las Condes pagan más por poder adquisitivo y por bencina/distancia), acceso (si el edificio no tiene estacionamiento y hay que pagarlo afuera). La negociación la mandan los **administradores** | **Cerrado**, con textura mayor a la pedida |
| — (no se preguntó el precio) | Lo dio igual: mantenciones "entre 80, 100, 150" mil, aclarando que es memoria de hace tiempo | **Corrobora** la banda baja-media de los CLP 80.000–220.000 de Habitissimo. No la contradice |
| — (no se preguntó por utilidad) | **La utilidad está sobre todo en los correctivos y repuestos, no en la mantención** — matizado por él mismo horas después, ver 3.3.3: la mantención sí es rentable, pero no lo sería sin las reparaciones, y su función es retener al cliente: "a esos 100 equipos hay que cambiarle piola, motor, botón… eso es lo que hace que el negocio sea relativamente rentable". La tarifa mensual "no te da mucho para cubrir una nómina" e incluye visitas por falla ilimitadas y guardia hasta las 22:00, con técnicos nocturnos para atrapamientos y emergencias | **Corrige un supuesto propio.** Es el hallazgo más importante del mes en materia de pricing |

**Calidad de la fuente, que es lo que decide cuánto peso se le da.** Declaró tres veces el límite de su conocimiento —"nunca he entrado en ese ramo", "lo que yo te diga es muy superficial"— y corrigió el encuadre del fundador sin que se lo pidieran: **"no es tan negocio redondo como tú crees."** Ese perfil es el de un informante neutral: no tiene nada que ganar, marca su propia incertidumbre y corrige en vez de complacer. Consecuencia práctica: **sus afirmaciones sobre operación y estructura de costos pesan mucho; su rango de precios pesa como corroboración y no como fuente primaria.**

**Qué se hace con esto, en orden:**

1. **El pitch cambia de denominador.** Deja de apoyarse en el margen de la mantención —la línea que el administrador ya tiene comprimida— y pasa a participación sobre el ingreso total por equipo, más el argumento de la revisita no facturada. Ver pricing, secciones 4.2 y 9.1.
2. **El protocolo de lectura de Gonzalo se recalibra** (sección 3.2.1): un margen delgado en la mantención ya no es señal de que esté sombreando.
3. **No se le agradece con una demo ni se convierte en pitch.** Respondió una consulta de mercado; convertir eso en venta es la forma más rápida de cerrar el canal. Se agradece corto y específico, mostrando que se entendió lo que dijo — esa es la única reciprocidad que corresponde ahora. **Ejecutado el mismo 11 de agosto**, ver 3.3.2.
4. **Se le reserva un segundo toque, y uno solo**, para lo que él sí domina y que nadie más puede dar sin interés en juego (sección 3.8). **Reasignado el 11 de agosto de incidencia de fallas a rutina diaria y tamaño de cartera**, porque Abel y Jesús siguen en silencio y el ratio es lo que bloquea la decisión de precio de septiembre.

**Lo que NO se hace con él:** ni lanzarle el estimado desviado de "100 lucas" —ya está gastado, sección 3.7—, ni pedirle datos de sus propios clientes, ni pedirle que presente a nadie. Es un informante neutral y su valor depende de que siga siéndolo.

#### 3.3.2 Agradecimiento enviado el 11 de agosto — evaluación y el costo que dejó

Se envió el mismo día, adelantándose al toque de la semana 1 que preveía la sección 3.8. Texto enviado:

> Hola, Daniel. Está mucho más completa la explicación de lo que esperaba y me sirve bastante.
>
> Me queda claro que el valor de la mantención no depende solamente del equipo: también pesan las paradas, la zona, los traslados, la negociación con el administrador y, especialmente, cuántas fallas termina absorbiendo el contrato. También es muy relevante lo que mencionas de los correctivos como parte importante de la rentabilidad.
>
> Y tranquilo por la reunión, no hay problema. Gracias por tomarte el tiempo de explicármelo.

**Cumple lo que tenía que cumplir:** corto, sin pitch, sin reabrir la demo que él no tocó, y **lo libera de la reunión olvidada sin cobrarle culpa** — con un informante neutral, la deuda de culpa no se cobra, se perdona, porque lo que se quiere de él es información futura y no una reunión pasada. Además le devuelve su propia explicación parafraseada y correcta, que es la forma más eficiente de aumentar la probabilidad de una segunda respuesta: la gente que se siente entendida vuelve a responder. La reciprocidad se pagó en atención demostrada, no en producto.

**El costo que sí dejó, y es de anclaje.** La frase "es muy relevante lo que mencionas de los correctivos como parte importante de la rentabilidad" le comunica la conclusión que se sacó. Consecuencia operativa concreta:

| Pregunta | A quién va ahora | Por qué |
|---|---|---|
| **Proporción del ingreso correctivo frente a mantención** | **A Gonzalo, en el almuerzo** (pricing §8.2, pregunta 7) | Daniel quedó anclado: ya sabe qué respuesta calza con el resumen que validó, y hay riesgo de que la infle por consistencia o cortesía |
| **Llamados por falla al mes y vueltas por falla** | **Sin fuente asignada.** Era para Daniel en la semana 2, pero su toque se gastó en rutina y cartera cuando Abel y Jesús no respondieron (sección 3.8) | Son hechos contables que él vive y atiende, y el anclaje no los distorsiona como a una proporción estimada — pero el ratio bloquea el precio y esto solo mejora el pitch. Se reintenta solo si él vuelve a abrir el canal |

**El otro costo, menor: se cerró la continuidad del hilo.** El mensaje termina en agradecimiento, sin pregunta y sin bucle abierto, así que la siguiente consulta ya no puede colgarse del mismo intercambio como si fuera continuación. Eso **no quema nada**: solo obliga a que el segundo toque llegue con distancia. Regla que se deriva y aplica a cualquier informante neutral: **una consulta que llega horas después del agradecimiento convierte el agradecimiento en envoltorio del pedido real**, y eso es lo único que dañaría la relación. Mínimo cinco días; la ventana de la semana 2 del viaje cumple de sobra. Excepción: si él responde dejando puerta abierta explícita, esa puerta se usa en un par de días y sin costo.

#### 3.3.3 Segundo audio no solicitado (11 de agosto) — lo que dice, y lo que no se puede concluir de él

Llegó **minutos después del agradecimiento de cierre y sin pedirlo**, explicando la brevedad anterior: "estaba en un foso". Un informante que amplía por iniciativa propia después de un cierre es la señal de disposición más fuerte recibida de los cuatro contactos, y **es lo que habilita el segundo toque antes de la semana 2** sin violar la regla de distancia de la sección 3.3.2: el bucle lo reabrió él, no nosotros.

**Contenido, y el detalle importante es que se corrigió a sí mismo:** la escalera de ingreso tiene tres tramos, no dos —mantención, correctivos, y **modernizaciones y reparaciones grandes como el tramo "jugoso"**—, y la mantención "se significa más de tener el cliente como tal… si es verdad que es rentable, pero si no hubiera reparaciones, no". Enumeró además el stack de costo fijo (uno o dos vehículos, técnicos de ruta, saca fallas, guardias nocturnas y de fin de semana, herramientas) y dejó un hallazgo de producto: la guardia nocturna se consume en llamados banales —"se apagó una lámpara", "dejaron las luces de cortesía encendidas"— y no solo en atrapamientos. Registro completo en pricing, sección 4.3.

**Tres cosas que no se concluyen, y se dejan escritas como abiertas para que nadie las lea como dato:**

| Punto | Estado | Cómo se cierra |
|---|---|---|
| **El "saca fallas" como línea propia de nómina** | **Conflicto abierto.** Él lo enumera aparte, pero también dice "a ese mismo técnico tienes que pagarle guardias", lo que es compatible con una sola persona. La entrevista de Gonzalo indica que es el mismo técnico de mantención en modo reactivo, y la lectura de que el nombre es una distinción administrativa para el pago por falla es **razonamiento del fundador, no dato de campo** | **Parcialmente cerrado el mismo día (3.3.4):** el modelo existe, se llama "técnico universal" y algunas empresas lo aplicaban, pero él declara no saber si sigue vigente. Falta el presente, y lo dan Abel o Jesús, que administran nómina |
| **"100 clientes" y "100 equipos" usados como sinónimos** | **Hipótesis**, no conclusión: sugiere un cliente típico de un edificio con un ascensor, o sea punto de vista residencial pequeño | **Descartada el mismo día (3.3.4):** cuenta en ascensores y distingue explícitamente edificio de equipo ("dos ascensores en la mañana en un edificio", "edificios muy altos que tienen tres ascensores"). El uso intercambiado fue economía del habla, no modelo mental |
| **Cuánta capacidad de ruta se come la atención de fallas** | Sin dato | **Respondida en dirección, no en magnitud (3.3.4):** las fallas cercanas se asignan al técnico que está en ruta. Ocurre, no está cuantificado, y por eso el extremo alto del ratio derivado es un techo |

**Y la advertencia que atraviesa todo esto:** el alcance verificado de la fuente es su propia rutina. La afirmación de que ve varias empresas sigue siendo heredada y sin verificar (advertencia de la sección 3.3), así que nada de este audio se puede presentar como lectura del rubro.

#### 3.3.4 Tercera respuesta (11 de agosto) — la que desbloquea el precio de septiembre

Respuesta al segundo toque de la sección 3.8, el mismo día. **Con esto el mes cumple su objetivo principal de calibración: la variable que bloqueaba la decisión de precio dejó de estar vacía.**

| Dato | Textual | Estado |
|---|---|---|
| Mantenciones por día | "entre tres y cuatro mantenimientos diarios… a veces es como mucho, pero es lo que se maneja" | **Dato de campo.** Forma del día: dos ascensores en la mañana en un edificio, dos en la tarde |
| Techo del día | "hay edificios muy altos y tienen tres ascensores, y ahí pasa todo el día" | **Dato de campo.** La ruta se mide en ascensores, no en direcciones |
| Cartera de una mediana | "las empresas así medianas normalmente tienen 100, ciento y tanto de ascensores" | **Dato de campo**, sin hedge |
| Cartera de una multinacional | "me imagino que esas ya tienen como 1.000 equipos" | **Especulación declarada por él.** Orden de magnitud |
| Técnico universal | "antes existía… algunas empresas lo aplicaban; **en la actualidad, no sé**" | Modelo histórico confirmado, **vigencia actual desconocida** |
| Asignación de fallas | "estás haciendo mantenimiento y falló un ascensor que está al lado, normalmente llaman a ese técnico" | **Dato de campo**, sin magnitud |

**El ratio no lo dijo: se deriva, y eso queda escrito así.** 3–4 mantenciones diarias × ~21 días hábiles, con periodicidad mensual por normativa, da **60–84 equipos por técnico**. La verificación cruzada es lo que le da peso: sus audios anteriores dijeron "uno o dos técnicos de mantención" y "100, ciento y tanto de ascensores" para una mediana, y 100–150 ÷ 60–84 da 1,6 a 2,4 técnicos. **Tres afirmaciones hechas en momentos distintos, sin conocer el modelo, que cierran entre sí.** Desarrollo completo en pricing, sección 4.4.

**El hallazgo que no se preguntó y vale más que el ratio:** *"en la actualidad el técnico de mantenimiento se podría decir que es el que menos conocimiento tiene, que eso no debería ser así, pero es lo que está pasando porque contratan mano de obra barata."* Describe al usuario primario del producto, le da causa estructural —decisión de costo del empleador, no brecha transitoria de capacitación— y viene como crítica al rubro desde una fuente neutral, no como halago a la solución. **Reencuadra el pitch:** no es ahorrarle tiempo a un experto, es hacer que la mano de obra que el cliente ya eligió contratar rinda como una más experta. **Y es una restricción de producto, no solo un argumento:** un usuario con menos base detecta peor una respuesta incorrecta, así que exige más evidencia y más resguardo de seguridad, no menos.

**Qué quedó sin responder, y no se rellena por deducción:** el tamaño de la empresa más chica, la incidencia de fallas al mes, y si el técnico universal sigue vigente hoy. **Y el test de procedencia quedó inconcluso:** la pregunta estaba redactada para que hablara de "las empresas con las que has trabajado" y respondió sobre el segmento en general, con especulación declarada en el extremo grande. **La afirmación heredada de la sección 3.3 sigue sin verificar**, así que la banda del ratio se usa para decidir internamente y no se cita como dato de mercado ante terceros.

### 3.4 Abel — ratio equipos/técnico desde empresa mediana

Dirige el equipo de Tecnicall; sabe de memoria cuántos técnicos tiene y cuántos equipos cubren.

> Abel, una consulta operativa que seguro manejas: en empresas del tamaño de Tecnicall, ¿cómo se distribuye la carga? Me refiero a si un técnico típicamente lleva una cartera fija de equipos o va rotando según la contingencia.
>
> Y lo de la demo sigue pendiente cuando tengas 20 minutos, me avisas tú.

**Por qué funciona:** se pregunta sobre el modelo operativo, no sobre sus números. Pero para responder va a tener que decir algo como "cada técnico lleva sus 40-50 equipos fijos" o "rotamos según zona y tenemos 8 técnicos para 300 equipos". La información sale como contexto de la respuesta, no como dato pedido.

**Qué resuelve:** un punto de la distribución de ratio equipos/técnico. Junto con la respuesta de Jesús, da dos puntos de empresas de tamaños distintos.

### 3.5 Jesús — ratio equipos/técnico desde empresa chica

Técnico activo en Elemont, empresa pequeña que fabrica e importa.

> Jesús, una pregunta de tu día a día: ¿cómo está organizada la carga de trabajo en tu empresa? Me refiero a si cada técnico tiene una ruta fija de equipos o van asignando según las emergencias del día.
>
> Lo de la demo sigue en pie cuando vuelvas, me avisas.

**Por qué funciona:** mismo enfoque que Abel. Pregunta sobre organización, no sobre números. Él va a responder con su realidad ("yo llevo como 30 equipos fijos y además atiendo emergencias") y da el dato que se necesita.

**Qué resuelve:** el ratio en una empresa chica, que es el caso más común del mercado (cola larga de microempresas).

### 3.6 Qué cierra cada respuesta

| Contacto | Pregunta indirecta | Supuesto del pricing que resuelve | Estado al 11 ago |
|---|---|---|---|
| Gonzalo | Qué tan apretados están los márgenes | §5 tabla de resistencia (CLP 40.000 de margen por equipo) | Sin responder; va al almuerzo |
| Daniel | Estructura de facturación y variabilidad de precios | §4 rango de mantención, y si el Modelo C habla el idioma del cliente | **Respondida.** Ambas cerradas, más el hallazgo de dónde vive la utilidad (§3.3.1), la escalera de ingreso completa (§3.3.3) y, en el segundo toque, la rutina diaria y el tamaño de cartera (§3.3.4) |
| Abel | Cómo se distribuye la carga en empresa mediana | §5 tensión del ratio equipos/técnico (22–44 vs. 60–100) | Pendiente. **La tensión ya se resolvió con dato derivado a favor de 60–84** (§3.3.4), así que su respuesta pasa a verificar, no a habilitar |
| Jesús | Cómo se distribuye la carga en empresa chica | §5 tensión del ratio en la cola larga de microempresas | Pendiente. **Sigue siendo la única fuente prevista para el piso de la distribución**: el dato de campo cubrió la mediana y la multinacional, no la empresa más chica |

Con cuatro respuestas independientes de operadores reales, los supuestos se convierten en un rango citable. Eso es infinitamente más defendible que el promedio derivado de dos supuestos propios con el que hoy trabaja el documento de pricing. **Al 11 de agosto hay un solo operador respondiendo, y por derivación: alcanza para decidir el precio internamente, no para citarlo como rango de mercado.**

**Lo que la primera respuesta enseñó sobre el método, y aplica a los dos mensajes pendientes:** la pregunta indirecta no solo consiguió el dato pedido, consiguió uno que no se había pedido y que valía más. Eso pasa porque preguntar "cómo funciona el rubro" invita a explicar el negocio completo, mientras que preguntar un número invita a entregar un número. Con Abel y Jesús se mantiene el formato tal cual, y el segundo toque —si hace falta— **invita a responder por audio**, que fue el canal por el que llegó esta respuesta y explica su longitud.

### 3.7 Si no responden o responden vago — rescate con estimado desviado

Segundo toque autorizado **solo con Abel, Daniel y Jesús**, nunca con Gonzalo (sección 3.2.2). La condición que ellos sí cumplen y él no: ninguno está evaluando una participación en el negocio, así que no tienen incentivo para distorsionar la corrección. Y con 0% de conversión a piloto, el costo de "quedar como que no se sabía" con ellos es bajísimo.

**El orden importa y no se invierte:** pregunta abierta primero (el mensaje del lunes tal como está), estimado solo como rescate si la respuesta no llega o llega vaga. Por dos razones:

- La pregunta abierta da textura —rangos, de qué depende—; el estimado da un bit.
- El estimado arrastra sesgo de aquiescencia: ante un número plausible la gente tiende a validarlo por cortesía o pereza ("sí, por ahí va"), y se termina "confirmando" el propio supuesto en vez de midiendo la realidad.

**La técnica, si se llega al rescate: se lanza el número levemente desviado, no el exacto.** La gente corrige un número equivocado con mucho más ganas de las que confirma uno correcto. *"Me da la impresión de que un técnico lleva unos 20 equipos, ¿voy bien?"* a alguien que lleva 45 provoca corrección inmediata y precisa; el número exacto provoca un "sí" sin información.

| Contacto | Estimado desviado a lanzar si la respuesta abierta no llega |
|---|---|
| Daniel | ~~"Me da la impresión de que una mantención ronda las 100 lucas por equipo, ¿voy bien?"~~ **Gastado el 11 de agosto:** entregó el rango espontáneamente (80–150) sin necesidad de anclaje. Lanzarlo ahora sería preguntar algo ya contestado y quemaría el único toque que queda disponible con él |
| Abel | "Tenía la idea de que un técnico lleva unos 20 equipos, ¿va por ahí?" |
| Jesús | Mismo formato que Abel, ajustado a empresa chica |

Aplica también, con la misma lógica y cero riesgo, en las llamadas de outbound sobre el registro MINVU: son desconocidos sin relación previa ni interés en juego.

**Regla que se deriva del caso Daniel:** cada contacto de este grupo tiene presupuesto de **un** segundo toque. Si la pregunta abierta ya se respondió, ese toque no se gasta en confirmar lo que se sabe — se gasta en la siguiente pregunta de mayor valor que esa persona pueda contestar sin interés en juego (sección 3.8).

### 3.8 Follow-up durante el viaje

**Actualizado el 11 de agosto tras las respuestas de Gonzalo y Daniel.** El mensaje del lunes ya cerró el diagnóstico operativo; el viaje ejecuta entrega e ingesta, no re-vende.

| Semana | Track Gonzalo | Track de calibración (Abel, Daniel, Jesús) |
|---|---|---|
| 1 (17–21 ago) | Si **no** llegaron los manuales: recordatorio suave de una línea, apoyado en su propia frase ("estoy pendiente de mandarte los manuales"). Si llegaron: ingesta + visto bueno + pedir nombres de los dos ingenieros | **Nada.** El agradecimiento a Daniel ya se envió el 11 de agosto (sección 3.3.2) y no se reabre antes de cinco días. Con Abel y Jesús el mensaje del lunes sigue vigente y no se apura |
| 2 (24–28 ago) | Proponer día concreto del almuerzo (mar 8 o mié 9 sep). Ya no es "¿almorzamos?": él lo confirmó | Segundo toque con Abel y Jesús: rescate con estimado desviado (sección 3.7), invitando a responder por audio. **Con Daniel ya no queda toque:** su segundo audio no solicitado reabrió el hilo el 11 de agosto y el toque se adelantó a esa ventana (abajo) |
| 3 (31 ago – 2 sep) | Avisar el regreso. Si los ingenieros ya tienen acceso: exportar `bin/pilot_metrics --with-questions` antes de que roten logs | Nada. Si no respondieron dos veces, se reclasifican como leads del registro MINVU y no se insiste |

**El segundo toque con Daniel se adelantó a la ventana del 11 de agosto, y el motivo es que él reabrió el hilo.** La regla de los cinco días de la sección 3.3.2 existe para que una consulta no convierta el agradecimiento en envoltorio del pedido real; **cuando el informante amplía por iniciativa propia después del cierre, esa excepción ya estaba escrita** ("si él responde dejando puerta abierta explícita, esa puerta se usa en un par de días y sin costo"). Esperar dos semanas habría desperdiciado la única ventana caliente del mes.

**En qué se gasta, y la decisión cambió respecto de lo planificado.** La tabla de escenarios de abajo preveía gastarlo en incidencia de fallas si Abel o Jesús respondían el ratio. **Al 11 de agosto los dos siguen en silencio**, así que se aplica el segundo escenario: el toque se gasta en **rutina diaria y tamaño de cartera**, que es el pendiente 1 del pricing y el que bloquea la decisión de precio de septiembre. La incidencia de fallas solo mejora el argumento de venta y queda sin fuente asignada.

**Mensaje redactado el 11 de agosto** (cuatro bloques cortos, un solo tema de fondo — cómo se ve un día y cómo se ve una cartera):

> Gracias, compañero.
>
> Te robo una última de curiosidad de tu día a día: ¿cuántas mantenciones alcanza a hacer un técnico humanamente en un día? Y una ruta normal, ¿de cuántos ascensores estamos hablando?
>
> ¿Y las fallas cómo entran en ese día? ¿Se alcanzan a meter entre las mantenciones, o te desarman la ruta?
>
> Y una más: las empresas con las que has trabajado, ¿de qué tamaño son en cantidad de ascensores? La más chica, la más grande, y cuál diría que es lo normal.
>
> Te pregunto porque tú lo ves desde el terreno y yo tengo una idea muy vaga. Audio si es más fácil, sin apuro.

**Tres decisiones de redacción que valen como método, porque cada una evitó contaminar el dato:**

| Decisión | Por qué |
|---|---|
| **La pregunta de fallas no trae taxonomía.** El borrador preguntaba si la falla "es de algún componente de la mantención o algo que surgió como emergencia" | Es una clasificación inventada por el fundador ofrecida para que la valide. La respuesta más probable es "sí, exacto", que confirma el supuesto propio y no mide nada — el sesgo de aquiescencia que la sección 3.7 ya prohíbe. Preguntar **cómo entran las fallas en el día** deja que él ponga las categorías, y de paso entrega cuánta capacidad de ruta consume la atención de fallas |
| **No se pide el promedio de equipos por mantenedora, se pide la forma:** la más chica, la más grande, y qué considera normal | El promedio del universo ya está calculado (≈200) y el propio pricing dice que engaña, porque las multinacionales concentran y hay cola larga de microempresas. "Cuál diría que es lo normal" es lo más cerca de una mediana que se puede obtener sin pedirle aritmética |
| **La pregunta de tamaño dice "las empresas con las que has trabajado", no "las empresas que ves"** | No da por buena la afirmación heredada de la sección 3.3. Si su respuesta describe una sola operación, el supuesto queda descartado sin haber tenido que preguntarlo de frente; si describe varias, queda verificado. **La verificación viaja dentro de una pregunta que se iba a hacer igual** |

**Lo que este toque puede y no puede cerrar:** acota el rango de tamaño de cartera y da la rutina real de un técnico, que es insumo directo del Modelo C. **No cierra el ratio equipos/técnico como dato de campo del rubro** — para eso hace falta Abel o Jesús, que administran nómina y saben cuántos técnicos cubren cuántos equipos. Leer su número como lectura del mercado sería exactamente la conclusión sobre un supuesto que la sección 3.3 marca como no verificado.

**Respondido el mismo día, y con las tres preguntas contestadas** (sección 3.3.4): 3–4 mantenciones diarias, cartera de 100–150 equipos en una mediana, y la asignación de fallas por proximidad. De ahí se deriva la banda de 60–84 equipos por técnico que desbloquea el pendiente 1 del pricing. **La decisión de gastar el toque en el ratio en vez de en la incidencia de fallas fue la correcta**, y el criterio que la ordenó vale para lo que queda del mes: **entre dos preguntas buenas, se gasta el único toque en la que bloquea una decisión, no en la que mejora un argumento.**

**Lo que confirmó del método:** las tres preguntas volvieron respondidas y en orden, la de fallas sin taxonomía devolvió información que no se había pedido —el modelo del técnico universal— y la pregunta de cartera devolvió el segmento en general en vez de sus propias empresas, lo que **dejó el test de procedencia inconcluso.** La lección para Abel y Jesús: si se necesita que la respuesta hable de su propia operación y no del rubro, hay que pedirlo con el sujeto explícito, porque la formulación amable invita a generalizar.

**Y con esto el presupuesto de toques con él queda en cero.** No hay tercer mensaje: si de esta respuesta salen preguntas nuevas, esperan a que él vuelva a abrir el canal. **Lo que corresponde ahora es un agradecimiento corto y específico, sin pregunta**, igual que el del 11 de agosto y por la misma razón: es la única reciprocidad que no lo convierte en prospecto.

**Tabla de escenarios original, conservada porque la regla sigue aplicando a Abel y Jesús:**

| Escenario al lunes 24 de agosto | En qué se gasta el toque |
|---|---|
| Abel **o** Jesús respondieron el ratio | Incidencia de fallas y vueltas por falla. Cierra el pendiente 4 del pricing y cuantifica el pitch |
| Silencio de los dos | Rutina diaria y tamaño de cartera, porque el ratio decide si el cobro por equipo supera el piso de costo (pendiente 1) y la incidencia solo mejora el argumento de venta. **Escenario que se materializó** |

Lo que no se hace en ningún escenario es mandar dos mensajes distintos ni volver por tercera vez.

**Con Gonzalo no se reabre la pregunta de margen por mensaje** salvo que él la retome; va al almuerzo, ahora con la textura esperada ya definida (sección 3.2.1).

### 3.9 Lo que NO se hace

- No se pronuncia "socio". La secuencia es asesor → asesor recurrente → socio, y hoy estamos en el primer escalón.
- No se propone ni se insinúa precio propio.
- No se abre la conversación de estructura de participación. Eso es del almuerzo de septiembre, presencial y con tiempo (ver Plan General, sección 9.3).
- No se nombran fuentes de entrevistas.
- No se muestra arquitectura, modelos ni costos. Solo el qué.
- No se acepta ni se explora el módulo administrador de edificios.
- **No se insiste dos veces por una reunión.** La demo queda como puerta abierta, una línea, sin pedir fecha.
- **No se le lanza a Gonzalo un estimado propio de margen para que lo confirme o lo corrija** (sección 3.2.2). Con los otros tres sí, y solo como segundo toque (sección 3.7).
- **No se corrige ni se debate la cifra de margen que él dé**, aunque no cuadre con la aritmética. Se anota (sección 3.2.1).

---

## 4. 11 de agosto – 2 de septiembre — viaje, cero desarrollo

Regla dura heredada: cualquier hallazgo que exija corrección de código se anota y se prioriza para el lunes 7 de septiembre. No se abre una rama de desarrollo durante el viaje salvo una regresión de seguridad crítica.

Corren en paralelo tres actividades pasivas, ninguna de las cuales requiere ingeniería activa:

### 4.1 Chile — track Gonzalo

**Estado al inicio del viaje:** compromiso operativo escrito (manuales + un par de ingenieros + almuerzo), archivos aún no recibidos, margen sin responder. Ver sección 3.2.3.

Los tres toques de la sección 3.8, uno por semana, con propósito único cada uno. Ni más ni menos.

Cuando lleguen los manuales: se cargan y se entregan credenciales **a los ingenieros nombrados** en el momento, con el kit de la sección 2.2, y se avisa el visto bueno que él pidió como condición para las pruebas en la empresa. Cargar un manual es ingesta, no desarrollo, y no rompe la regla de la ventana.

Se registra cada pregunta que falló o que devolvió "no hay evidencia suficiente". Es insumo directo de la batería de generalización del benchmark. Revisión asincrónica de `bedrock_daily_costs` para ver si hay uso real y qué volumen genera — primer dato de volumen por usuario real si los ingenieros alcanzan a probar durante el viaje.

**Ese registro no se hace a mano:** el reporte de piloto ya entrega por interacción la pregunta, la respuesta y los chunks recuperados, y ya cuenta las preguntas repetidas y las reformulaciones rápidas de forma determinista. Se exporta una vez por semana durante el viaje —los logs rotan y un deploy los borra— y esa lectura reemplaza cualquier desarrollo de feedback (ver [PLAN_SEPTIEMBRE_2026.md](PLAN_SEPTIEMBRE_2026.md), sección 5.4).

### 4.2 Venezuela — laboratorio

Activación del uso sin cobro con la empresa de los hermanos, en cuenta aislada. Durante el viaje es la única fuente disponible de datos de adopción de voz frente a texto y de condiciones acústicas reales de foso y sala de máquinas antes de octubre.

**Vale más de lo que parece**, porque el informe correctivo del mantenedor y el informe del certificador comparten el mismo mecanismo —dictar, transcribir, confirmar, estructurar, borrador editable— y solo difieren en formato de salida y marco regulatorio. Es la prueba funcional del pipeline de septiembre con usuario real y riesgo comercial cero.

Tres cosas quedan explícitas: **no se monetiza** —solo les ahorra costos, y con eso basta—, **no cuenta como señal de mercado chileno** porque el sesgo familiar garantiza que lo usen, y **los hermanos no son mentores ni red de apoyo**: no es mentoría directa ni disponibilidad ilimitada. Ver Plan General, sección 10.

### 4.3 Chequeo de caja y calce del depósito

La brecha de CLP 8.000.000 que esta sección declaraba crítica **era un error de cálculo** —no se estaba contando el burn mensual normal como salida legítima— y ya está cerrada: el residuo sin explicar es de ≈ CLP 1.000.000, que es ruido sobre dos meses de gasto doméstico. Ver Plan General, sección 6.2. **Se levanta la restricción de no tocar el presupuesto.**

Lo que sí queda como tarea, y hay que hacerla **antes del 11 de agosto** porque se resuelve en Chile: cruzar la fecha de facturación de las tarjetas con el vencimiento del depósito a 30 días, y confirmar si el producto admite retiro parcial (Plan General, sección 6.3). Es media hora y evita romper capital fuera de ciclo.

---

## 5. Presupuesto del viaje

Cifras del control de gastos, no estimaciones. **Todo en euros:** el resumen de la planilla dice "USD" pero la columna de detalle está rotulada "Monto EU" y el gasto ocurre en Europa, así que el encabezado se trata como error de rótulo.

| Concepto | Estado | Monto | En CLP a 1.050 |
|---|---|---:|---:|
| Presupuesto total del viaje | Definido | EUR 7.000 | CLP 7,35M |
| Vuelos, alojamiento, seguro y preparación | **Ya pagado** | EUR 3.600 | CLP 3,78M |
| Saldo disponible para la ventana del viaje | Comprometido | EUR 3.400 | CLP 3,57M |

El runway trabaja con **EUR 3.500 descontados** como saldo comprometido, criterio conservador frente a los EUR 3.400 de la planilla. Esos EUR 100 de holgura equivalen a CLP 105.000 y **absorben la comisión internacional y el spread cambiario** de pagar con tarjeta en moneda extranjera (1,5%–3% en Chile, ≈ CLP 70.000 sobre este monto), así que no se suman aparte. El descuento ya está aplicado en el Plan General, sección 6.1.

**Cómo se paga:** con tarjeta de crédito durante el viaje, y el estado de cuenta se liquida **en un solo pago apenas se libere el depósito a plazo**. Sin cuotas, sin intereses: es una salida única de caja y no un arrastre de tres meses.

**Disciplina de la ventana:** el viaje es una ventana de gasto conocido y acotado, no una fuente de variabilidad. El techo son EUR 3.500, y cualquier gasto que lo exceda sale de la caja de decisión libre — 9,2 meses contados desde el 1 de septiembre, no los 15 del runway total.

**Tope de gasto de Danebo durante el viaje:** USD 40–60 para pruebas, sin cambios respecto del plan original. La calibración extraordinaria (USD 500 de APIs de Anthropic + CLP 200.000 de herramientas) ya está ejecutada y cerrada; no se repite.

---

## 6. Lo que se puede cerrar sin piloto, y por qué importa ahora

El costo **unitario** ya está resuelto en el repositorio y conciliado contra factura: USD 6,14–9,25 por 1.000 consultas RAG de texto, USD 5,32 por onboarding de un manual de 200 páginas, y un piso de precio de USD 27,74 / 34,68 / 46,23 por usuario/mes según margen objetivo de 50% / 60% / 70%. La fuente canónica es [SAAS_COST_MODEL_2026-06-12.md](SAAS_COST_MODEL_2026-06-12.md), respaldada por la reconciliación exacta de tokens facturados desde los logs de invocación en S3.

Lo que falta es **volumen**, y eso no requiere un piloto chileno. Se cierra por cuatro vías, dos de las cuales arrancan en esta ventana:

1. **Uso real en Venezuela** (sección 4.2) — arranca ahora.
2. **Volumen por entrevista experta**: los cuatro mensajes del lunes 10 (sección 3) buscan ratio equipos/técnico, márgenes y estructura de facturación. **Al 11 ago:** Gonzalo respondió lo operativo pero no el margen (queda para el almuerzo); **Daniel respondió y cerró estructura de facturación y variabilidad, más el hallazgo de dónde vive la utilidad del cliente** (sección 3.3.1); Abel y Jesús pendientes. La vía ya produjo su primer resultado con una sola respuesta de cuatro, lo que la valida como método.
3. **Carga sintética representativa** de una jornada tipo, corrida contra el pipeline real y leída desde los logs exactos. Costo: centavos. Se ejecuta en septiembre.
4. **Banda de sensibilidad sobre el volumen**, no sobre el costo unitario, verificando que el piso de precio sigue siendo rentable en el escenario pesimista. Se cierra en septiembre.

El costo de voz —minutos de audio, un driver económico distinto a tokens de una pregunta puntual— no está cubierto por el modelo vigente y tiene medición dedicada en septiembre.

Por qué importa ahora y no en octubre: **la única incógnita que el piloto de octubre debería tener que responder es la disposición real a pagar.** Todo lo demás debe llegar resuelto, y las dos vías que dependen de terceros arrancan en esta ventana.

---

## 7. Plan B de esta ventana

Nada de lo que se ejecuta en esta ventana depende de que Gonzalo avance a socio, ni de que ocurra una reunión:

- Los manuales, si los entrega, son un activo permanente que no se devuelve si la sociedad no ocurre.
- El acceso de sus técnicos es un piloto de uso, no un compromiso societario.
- El módulo certificador de septiembre no necesita a Gonzalo: su estructura ya está definida contra fuentes públicas (Plan General, sección 4). **Carlos Schwartz (TAQUIÓN-CERT) es el candidato directo para probar el módulo de certificación con o sin Gonzalo** — es el contacto que reveló la limitante crucial de usabilidad que llevó a la tesis de voz y conversación.
- Si Gonzalo se baja, el canal de adquisición es outbound sobre el registro MINVU: **220 mantenedoras y 56 certificadoras**, conteo oficial de la nómina al 3 de junio de 2026, pública y verificable.

**Clarificación sobre el rol de Abel, Daniel y Jesús:** no son el plan B de adquisición —la conversión de "sí" a piloto es 0%— pero **sí son fuentes de primera línea para calibrar pricing**. Los mensajes del lunes 10 (sección 3) los usan en ese rol: no se les pide piloto, se les pide opinión experta sobre el mercado. Si además responden a la puerta abierta de demo, es un bonus; pero el valor ya está en la información de mercado que pueden dar.

**Confirmado el 11 de agosto, y con una consecuencia de rol.** Daniel respondió tres audios el mismo día —uno de ellos sin que se lo pidieran— después de no haber convertido nunca a demo, y entregó tanto el hallazgo que corrigió el modelo de pricing como las dos cifras que desbloquearon la decisión de precio. Eso lo mueve de "contacto tibio que no convirtió" a **calibrador neutral del negocio del cliente**: la única fuente disponible que describe la economía del mantenedor sin tener nada que ganar con la respuesta. Es un rol distinto y más valioso que el de candidato a piloto, y se protege no pidiéndole nunca lo que no puede dar (piloto, referidos, datos de sus clientes). No es sociedad ni asesoría formal, y no se le propone ninguna de las dos: es una relación de información que funciona precisamente porque no tiene contrato.

**Regla:** se sacan los pilotos con Gonzalo sin proyectarse más allá de eso. La conversación de participación es de septiembre y no condiciona ninguna fecha de este documento.

---

## 8. Gates vigentes en esta ventana

| Gate | Origen |
|---|---|
| No entregar acceso a ingenieros/técnicos sin idioma español por defecto | Sección 2.1 |
| No ampliar acceso con fallo crítico conocido | Heredado del plan original |
| No convertir el viaje en desarrollo intensivo | Heredado del plan original |
| No pronunciar "socio", no proponer precio, no nombrar fuentes, no mostrar el cómo | Reglas fijas del Plan General, sección 0 |
| No valorar por escrito el aporte de la contraparte ni declarar interés unilateral en la sociedad antes del almuerzo presencial | Sección 3.2, corrección del 8 de agosto |
| No abrir el módulo administrador de edificios | Reforzado: Gonzalo lo propuso, se declina |
| No comprometer estructura de sociedad antes del almuerzo presencial | Plan General, sección 9.3 |
| El uso de Venezuela no cuenta como señal de mercado chileno | Plan General, sección 10 |
| No pagar el viaje en cuotas: se liquida en un pago contra la liberación del depósito | Plan General, sección 6.3 |
| No insistir dos veces por una reunión | Sección 3.9 |
| No revelar estimados propios de margen a Gonzalo antes de que el precio esté decidido internamente | Sección 3.2.2 |
| **No construir el pitch sobre el margen de la mantención.** El encuadre es participación en el ingreso total por equipo (mantención + correctivos) y protección de la revisita no facturada | Sección 3.3.1 y pricing §9.1 |
| **No convertir a un informante neutral en prospecto.** A quien responde una consulta de mercado no se le devuelve un pitch, una demo ni un pedido de referidos | Sección 3.3.1 |
| **No sacar conclusiones sobre supuestos.** Toda afirmación que sostenga una decisión se marca como dato de campo, derivación, especulación declarada por la fuente o razonamiento propio del fundador. Lo heredado del registro de entrevistas y no confirmado por la fuente se rotula como no verificado, y no se usa como premisa de una decisión de precio ni se cita ante terceros | Secciones 3.3 y 3.3.4; pricing §4.1 |
| **No ofrecer taxonomías propias en una pregunta de descubrimiento.** Si la pregunta trae la clasificación puesta, la respuesta más probable confirma el supuesto del que pregunta y no mide nada | Sección 3.8, sesgo de aquiescencia |
| No entregar cuentas a los técnicos con `PILOT_AUDIT_CAPTURE` apagado en producción | Sección 2.2 |
| La planificación no incluye fines de semana ni los cuenta como capacidad | Heredado del plan original |

---

## 9. Criterio de éxito de la ventana

**Cerrado el 3 de septiembre.** Tabla de veredicto en el encabezado de este documento. Resumen:

1. Manuales Gonzalo cargados → **sí.**
2. Fecha de almuerzo en calendario → **no** (sí verbal; anclar en septiembre).
3. Volumen real de ingenieros Gonzalo o Venezuela → **no cerrado** (Jesús usó la app; sin señal de adopción atribuible al track primario).
4. ≥2 de 4 contactos de mercado → **1 de 4** (Daniel). Criterio formal no cumplido; pricing igualmente habilitado para decidir en septiembre.
5. Calce depósito → **verificar en caja**, fuera de este cierre.

Nótese que **ninguno de los cinco era un entregable de código.** La ventana cumplió su trabajo principal: corpus real para el mes de construcción. Lo incompleto viaja a [PLAN_SEPTIEMBRE_2026.md](PLAN_SEPTIEMBRE_2026.md) sin reabrir agosto.

**Nota de método que sigue vigente.** El pricing de septiembre se apoya en **una** fuente (Daniel) y una derivación de rutina (60–84 equipos/técnico). Sirve para decidir internamente. No se cita como dato de mercado ni da por cerrada la verificación con Abel o con Jesús.
