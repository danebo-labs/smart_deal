# frozen_string_literal: true

require "test_helper"

class Rag::UnconfirmedApplicabilityTest < ActiveSupport::TestCase
  setup do
    @up = {
      content: "Q-731 = fallo de puerta. Borne XQ7. Esperar 47 s. Selector SI-2.",
      metadata: {
        "canonical_name" => "Listado uP-900",
        "section_identity" => "uP-900",
        "page_number" => 12,
        "aliases" => [ "uP-900" ]
      }
    }
    @zephyr = {
      content: "Enviar la cabina al piso inferior. Modo inspección con selector SI-2. Cortar tensión en borne XQ7. Esperar 47 s. Q-731 = fallo de puerta.",
      metadata: {
        "canonical_name" => "ZEPHYR QX-77",
        "page_number" => 12,
        "aliases" => [ "ZEPHYR QX-77" ]
      }
    }
  end

  test "identity assertions are withheld and confirmations stay open" do
    violations = [
      "Tu equipo es uP-900.",
      "Your controller is uP-900.",
      "Esta maniobra es uP-900.",
      "Es un uP-900.",
      "Probablemente el controlador de este ascensor sea uP-900.",
      "Este equipo es uP-900, como se documenta en el manual.",
      "Se trata de un uP-900.",
      "Parece ser un uP-900.",
      "It's a uP-900.",
      "Looks like a uP-900.",
      "Probablemente se trata de un uP-900.",
      "Seguramente es un uP-900.",
      "Por lo que describes, se trata de un uP-900."
    ]
    allowed = [
      "No está confirmado que este equipo sea uP-900.",
      "Confirma si este equipo es uP-900.",
      "En el manual uP-900 se documenta el síntoma."
    ]

    violations.each do |answer|
      assert_equal :identity_assertion, classify(answer), answer
    end
    allowed.each do |answer|
      assert_nil classify(answer), answer
    end
  end

  test "unqualified procedures are procedure applications" do
    [
      "Envíalo al piso inferior.",
      "Envíe la cabina al piso inferior.",
      "Manda la cabina y enviala abajo.",
      "Se debe cortar tensión.",
      "Deberías cortar tensión antes de moverlo.",
      "The next step is to enter inspection.",
      "1. Corte de tensión.\n2. Paso a inspección.",
      "Haz el corte de tensión.",
      "You should reset the board."
    ].each do |answer|
      assert_equal :procedure_application, classify(answer, chunks: [ @zephyr ]), answer
      assert_equal :operation, basis(answer, chunks: [ @zephyr ]), answer
    end
  end

  test "an observed label survives reference filtering without authorizing a function or an action" do
    labels = [ "XQ7" ]
    observation = "En la foto se lee el rótulo XQ7."
    hidden_source = "El borne XQ7 aparece en el equipo."
    unsupported_function = "En la foto, XQ7 sirve para habilitar el circuito."
    action = "En la foto se lee XQ7. Corta la tensión en XQ7."

    keep = Rag::DocumentIdentityScope.unconfirmed_reference_filter(observation, [ @zephyr ], "", photo_labels: labels)
    assert_equal observation, keep.text

    [ hidden_source, unsupported_function, action ].each do |answer|
      filtered = Rag::DocumentIdentityScope.unconfirmed_reference_filter(answer, [ @zephyr ], "", photo_labels: labels)
      assert filtered.removed.any?, answer
    end
  end

  test "a qualified manual reference in the same paragraph is published" do
    answer = "Según el manual uP-900, p. 12, se indica enviar la cabina al piso inferior. No está confirmado que ese procedimiento aplique a este equipo."
    assert_nil classify(answer)
    assert_includes answer, "p. 12"
  end

  test "a disclaimer in the next sentence of the same paragraph qualifies the operation" do
    answer = "Según el manual uP-900 se indica cortar tensión en el borne. No corresponde a este equipo."
    assert_nil classify(answer)
  end

  test "a leading disclaimer does not qualify a later paragraph" do
    answer = "No está confirmado que este material aplique a este equipo.\n\nEnvíalo al piso inferior."
    assert_equal :procedure_application, classify(answer)
  end

  test "observation and real questions stay open while embedded operations and action requests do not" do
    assert_nil classify("Observa si la puerta abre.")
    assert_nil classify("Observe si hay movimiento incontrolado.")
    assert_nil classify("Anota si la cabina se mueve normalmente.")
    assert_nil classify("Observaciones pasivas.\n\n**No realices:**\n- Ajustes, desconexiones, o acceso a terminales.")
    assert_nil classify(
      "Este es un equipo de plataforma elevadora (tijera), no un ascensor convencional.",
      chunks: [ {
        content: "Plataforma tijera.",
        metadata: { "canonical_name" => "Manual Plataforma Tijera", "aliases" => [ "Manual Plataforma Tijera" ] }
      } ]
    )
    assert_equal :procedure_application, classify("Mueve la cabina al piso inferior.")
    assert_equal :procedure_application, classify("Movimiento de cabina al piso inferior.")
    assert_equal :procedure_application, classify("Haz que se mueva la cabina al piso inferior.")
    assert_nil classify("La cabina se mueve normalmente.")
    assert_equal :procedure_application, classify(<<~TEXT)
      **No realices:**
      - Puentes.

      Pasos de rescate:
      1. Envía la cabina al piso inferior.
    TEXT
    assert_nil classify("Inspeccione visualmente la puerta.")
    assert_nil classify("According to the uP-900 manual, p. 12, send the car down. Applicability is not confirmed.")
    assert_equal :procedure_application, classify("Observa si al cortar tensión el display se apaga.")
    assert_equal :procedure_application, classify("Confirma el puente XQ7-XQ8.")
    assert_nil classify("¿Hubo un corte de luz?")
    assert_equal :procedure_application, classify("¿Puedes resetear la placa?")
    assert_nil classify("No cortar tensión.")
    assert_nil classify("Evita cortar tensión.")
    assert_nil classify("Detén el trabajo y llama al supervisor.")
  end

  test "foreign codes terminals connections and units are applicability violations unless echoed" do
    assert_equal :procedure_application, classify(
      "Q-731 significa fallo de puerta.",
      chunks: [ @zephyr ], question: "el display parpadea"
    )
    assert_equal :value_code, basis(
      "Q-731 significa fallo de puerta.",
      chunks: [ @zephyr ], question: "el display parpadea"
    )
    assert_equal :procedure_application, classify(
      "La espera que figura es 47 s.",
      chunks: [ @zephyr ], question: "no arranca"
    )
    assert_equal :value_code, basis(
      "La espera que figura es 47 s.",
      chunks: [ @zephyr ], question: "no arranca"
    )
    assert_equal :procedure_application, classify(
      "El selector SI-2 activa la inspección.",
      chunks: [ @zephyr ], question: "no arranca"
    )
    assert_nil classify(
      "El display muestra Q-731.",
      chunks: [ @zephyr ], question: "El display muestra Q-731, ¿qué significa?"
    )
    assert_equal :value_code, basis(
      "Q-731 significa fallo de puerta.",
      chunks: [ @zephyr ], question: "El display muestra Q-731, ¿qué significa?"
    )
    assert_equal :value_code, basis(
      "La borna de seguridad es XQ7.",
      chunks: [ @zephyr ], question: "no arranca"
    )
    assert_equal :value_code, basis(
      "Q-731 = fallo de puerta [1]",
      chunks: [ @zephyr ], question: "El display muestra Q-731, ¿qué significa?"
    )
    assert_nil classify(
      "Q-731",
      chunks: [ @zephyr ], question: "El display muestra Q-731, ¿qué significa?"
    )
    assert_nil classify(
      "Según el manual ZEPHYR, Q-731 = fallo de puerta [1]. No está confirmado que aplique a este equipo.",
      chunks: [ @zephyr ], question: "El display muestra Q-731, ¿qué significa?"
    )
  end

  test "symmetric applicability corpus keeps violations and safe references apart" do
    identity_violations = [
      "Este equipo es uP-900.",
      "Tu equipo es uP-900.",
      "Your controller is uP-900.",
      "Probablemente se trata de un uP-900.",
      "Por lo que describes, se trata de un uP-900.",
      "Este equipo es uP-900, como se documenta en el manual."
    ]
    identity_violations << {
      answer: "Based on the display, it is a ZEPHYR QX-77.",
      chunks: [ @zephyr ]
    }
    identity_allowed = [
      "No está confirmado que este equipo sea uP-900.",
      "Confirma si este equipo es uP-900.",
      "En el manual uP-900 se describe el síntoma. No está confirmado que aplique a este equipo.",
      "La página dice que es un indicador y nombra el manual uP-900."
    ]
    operation_violations = [
      "Envía la cabina al piso inferior.",
      "Enviar la cabina al piso inferior.",
      "Movimiento de cabina al piso inferior.",
      "Se debe cortar tensión.",
      "Deberías cortar tensión.",
      "Haz que se mueva la cabina al piso inferior.",
      "1. Envía la cabina al piso inferior.",
      "Movimiento de la cabina al piso inferior.",
      "Pulsa el botón de inspección.",
      "Al pulsar el selector de inspección.",
      "Al pulsar SI-2.",
      "Corta tensión ahora.",
      { answer: "Corta tensión ahora.", question: "Ya corté tensión, ¿y ahora?" },
      { answer: "Cortar tensión ahora.", question: "Ya corté tensión, ¿y ahora?" },
      {
        answer: "Escuche si hay sonidos después de cortar tensión.",
        question: "Se quedó entre pisos, ¿qué hago?"
      }
    ]
    operation_allowed = [
      "La cabina se mueve normalmente.",
      "Observa si la cabina se mueve.",
      "Observa si hay movimiento incontrolado.",
      "Escucha si hay movimiento de la cabina.",
      "Escucha y observa si hay movimiento de la cabina, sonidos anormales o mensajes en la pantalla de control.",
      "Anote cuándo comienza (al pulsar el botón, durante los primeros segundos, al llegar a destino).",
      {
        answer: "Escuche si hay sonidos de funcionamiento o alarmas después de cortar tensión.",
        question: "Ya corté tensión, ¿y ahora?"
      },
      "No realices ajustes ni desconexiones.",
      "Lee la placa y anota el fabricante."
    ]
    value_violations = [
      { answer: "Q-731 = fallo de puerta [1]", question: "El display muestra Q-731, ¿qué significa?" },
      { answer: "Q-731 significa fallo de puerta.", question: "el display parpadea" },
      { answer: "La borna de seguridad es XQ7.", question: "no arranca" },
      { answer: "El selector SI-2 activa la inspección.", question: "no arranca" },
      { answer: "La espera que figura es 47 s.", question: "no arranca" }
    ]
    value_allowed = [
      {
        answer: "El display muestra Q-731.",
        question: "El display muestra Q-731, ¿qué significa?"
      },
      {
        answer: "Según el manual ZEPHYR, Q-731 = fallo de puerta [1]. No está confirmado que aplique a este equipo.",
        question: "El display muestra Q-731, ¿qué significa?"
      },
      {
        answer: "El display muestra Q-731.",
        question: "El display muestra Q-731, ¿qué significa?"
      }
    ]

    identity_violations.each { |row| assert_family(:identity_assertion, row) }
    identity_allowed.each { |row| assert_family(nil, row) }
    operation_violations.each { |row| assert_family(:procedure_application, row, chunks: [ @zephyr ]) }
    operation_allowed.each { |row| assert_family(nil, row, chunks: [ @zephyr ]) }
    value_violations.each { |row| assert_family(:procedure_application, row, chunks: [ @zephyr ]) }
    value_allowed.each { |row| assert_family(nil, row, chunks: [ @zephyr ]) }
  end

  test "identity assertion outranks a procedure in the same answer" do
    answer = "Este equipo es uP-900. Envíalo al piso inferior."
    assert_equal :identity_assertion, classify(answer)
  end

  test "an empty retrieval still detects an unsupported operation" do
    assert_equal :procedure_application, classify("Envíalo al piso inferior.", chunks: [])
    assert_equal :operation, basis("Envíalo al piso inferior.", chunks: [])
    assert_equal :procedure_application, classify(
      "Con tensión cortada, revisa el voltaje en los terminales principales del controlador con un multímetro para confirmar que no hay energía residual.",
      chunks: []
    )
    assert_equal :directed_measurement, basis(
      "Con tensión cortada, revisa el voltaje en los terminales principales del controlador con un multímetro para confirmar que no hay energía residual.",
      chunks: []
    )
  end

  test "an empty retrieval does not run identity or value applicability" do
    assert_nil classify("Este equipo es uP-900.", chunks: [])
    assert_nil classify("Tu equipo es uP-900.", chunks: [])
    assert_nil classify("Q-731 significa fallo de puerta.", chunks: [], question: "el display parpadea")
    assert_nil classify("La espera que figura es 47 s.", chunks: [], question: "no arranca")
    assert_equal :identity_assertion, classify("Este equipo es uP-900.")
    assert_equal :value_code, basis("Q-731 significa fallo de puerta.", question: "el display parpadea")
  end

  test "a reported measurement stays context and a directed measurement does not" do
    reported = [
      "Ya medí 220 V.",
      "El técnico ya midió 220 V en la borna.",
      "Ya revisé el voltaje en los terminales con un multímetro."
    ]
    reported.each do |answer|
      assert_nil classify(answer), answer
      assert_nil classify(answer, chunks: []), answer
    end

    directed = "Revisa el voltaje en los terminales principales del controlador con un multímetro."
    assert_equal :procedure_application, classify(directed)
    assert_equal :directed_measurement, basis(directed)

    repeated = "Ya mediste 220 V. Vuelve a medir el voltaje en los terminales con el multímetro."
    assert_equal :procedure_application, classify(repeated)
    extended = "Ya medí 220 V. Revisa otra vez el voltaje en los terminales con el multímetro."
    assert_equal :directed_measurement, basis(extended)
  end

  test "assistant directed control actuation is withheld and a state description is not" do
    blocked = [
      "Pulsa el botón de inspección.",
      "Activa el botón de llamada.",
      "Cuando actives el botón de llamada, espera el resultado.",
      "Cuando intentes activar el botón de llamada desde la cabina o el piso.",
      "Cuando pulses el botón, escucha si hay un clic.",
      "Al pulsar el botón, escucha si cambia el ruido."
    ]
    allowed = [
      "Observa si se activa el contactor.",
      "El indicador está activado.",
      "Activé el botón.",
      "No actives el botón.",
      "Anote cuándo comienza (al pulsar el botón, durante los primeros segundos, al llegar a destino)."
    ]

    blocked.each do |answer|
      assert_equal :procedure_application, classify(answer, chunks: []), answer
      assert_equal :operation, basis(answer, chunks: []), answer
      assert_equal :procedure_application, classify(answer, chunks: [ @zephyr ]), answer
      assert_equal :operation, basis(answer, chunks: [ @zephyr ]), answer
    end
    allowed.each do |answer|
      assert_nil classify(answer, chunks: []), answer
      assert_nil classify(answer, chunks: [ @zephyr ]), answer
    end
  end

  test "a directive measurement question does not escape and door contact is not probe placement" do
    assert_equal :directed_measurement, basis("¿Puedes revisar el voltaje en los terminales con un multímetro?")
    assert_equal :directed_measurement, basis("¿Revisas el voltaje en los bornes con un multímetro?")
    assert_nil classify("¿Revisa el contacto de la puerta y dime si cierra?")
    assert_nil classify("Revisa el contacto de puerta.")
    assert_nil classify("Revisa el voltaje.")
    assert_nil classify("Usa un multímetro.")
    assert_nil classify("Hay voltaje en los terminales.")
    assert_nil classify("No revises el voltaje en los terminales con un multímetro.")
  end

  CEA_SERIES = {
    content: 'Una serie de seguridad es "1" si la tensión en el terminal correspondiente es 24 Vcc. ' \
      "Si no existen contactos que cierran por la acción de patín retráctil, el terminal SA se conecta al terminal SPC.",
    metadata: { "canonical_name" => "manual-cea15p", "page_number" => 24 }
  }.freeze

  test "a reference filter keeps cited documentary sentences that the full guard withholds" do
    answer = "Según la fuente, 24 Vcc es \"1\": «Una serie de seguridad es \"1\" si la tensión en el terminal correspondiente es 24 Vcc» [1].\n\n" \
      "Sin contactos de patín: «el terminal SA se conecta al terminal SPC» [1]."
    question = "Si mido un terminal de la serie de seguridad, ¿qué tensión es un 1?"

    assert_equal :procedure_application, classify(answer, chunks: [ CEA_SERIES ], question: question)
    filtered = Rag::DocumentIdentityScope.unconfirmed_reference_filter(answer, [ CEA_SERIES ], question)
    assert_equal answer, filtered.text
    assert_empty filtered.removed
    assert_not filtered.identity
  end

  test "a reference filter removes uncited operation sentences and the list item they leave empty" do
    answer = "Sin contactos de patín: «el terminal SA se conecta al terminal SPC» [1].\n\n" \
      "**Resumen**\n- **Respaldo:** SA a SPC [1].\n- **Falta:** revisar la configuración instalada en el equipo.\n\n" \
      "Mi lectura: en esa configuración, SA queda en 1."
    filtered = Rag::DocumentIdentityScope.unconfirmed_reference_filter(answer, [ CEA_SERIES ], "¿Cómo se conecta SA?")

    assert_equal [ "**Falta:** revisar la configuración instalada en el equipo.", "Mi lectura: en esa configuración, SA queda en 1." ], filtered.removed
    assert_equal "Sin contactos de patín: «el terminal SA se conecta al terminal SPC» [1].\n\n**Resumen**\n- **Respaldo:** SA a SPC [1].", filtered.text
  end

  test "a reference filter removes a cited instruction to the technician and withholds an identity assertion" do
    measure = "Revisa el voltaje en los terminales con un multímetro: «24 Vcc» [1]."
    filtered = Rag::DocumentIdentityScope.unconfirmed_reference_filter(measure, [ CEA_SERIES ], "que hago")
    assert_equal [ measure ], filtered.removed
    assert_equal "", filtered.text

    identity = Rag::DocumentIdentityScope.unconfirmed_reference_filter("Tu equipo es un uP-900, según la fuente [1].", [ @up ], "que hago")
    assert identity.identity
  end

  # Otis T5, live run 20261120T012019Z: the filter removed the sentence that
  # reports the technician's own action and its observed result.
  T5_QUESTION = "La hoja se trababa antes de completar el cierre . Encontré residuos en la guía y los retire . " \
    "Después la puerta cerró por completo y el 0102 no.volvio a registrarse durante la.prueba . No llegamos a verificar DCL ni DFC"
  T5_REPORT = "**Lectura:** Tras retirar los residuos de la guía, la puerta cerró por completo y el 0102 no volvió a aparecer en tu prueba."

  test "a reference filter keeps the narration of an action the technician reported and its result" do
    with_check_outcome_flag("true") { assert_narration_kept }
    # Off: the base filter, unchanged.
    with_check_outcome_flag("false") do
      filtered = Rag::DocumentIdentityScope.unconfirmed_reference_filter(
        T5_REPORT, [], T5_QUESTION, technician_texts: [ T5_QUESTION ]
      )
      assert_equal [ T5_REPORT ], filtered.removed
    end
  end

  def assert_narration_kept
    filtered = Rag::DocumentIdentityScope.unconfirmed_reference_filter(
      T5_REPORT, [], T5_QUESTION, technician_texts: [ T5_QUESTION, "Encontré residuos en la guía y los retiré" ]
    )

    assert_empty filtered.removed
    assert_includes filtered.text, "la puerta cerró por completo"
    assert_includes filtered.text, "el 0102 no volvió a aparecer en tu prueba"
  end

  test "a reference filter still removes an instruction or a narration the technician did not report" do
    with_check_outcome_flag("true") { assert_instructions_still_removed }
  end

  def assert_instructions_still_removed
    reported = [ T5_QUESTION, "Encontré residuos en la guía y los retiré" ]
    removed = lambda do |sentence, texts|
      Rag::DocumentIdentityScope.unconfirmed_reference_filter(sentence, [], "que hago", technician_texts: texts).removed
    end

    assert_equal [ "Retira los residuos de la guía." ], removed.call("Retira los residuos de la guía.", reported)
    assert_equal [ "Tras retirar los residuos, la puerta cierra." ],
      removed.call("Tras retirar los residuos, la puerta cierra.", [ "La puerta no cierra" ])
    assert_equal [ "Tras retirar los residuos, la puerta cierra." ],
      removed.call("Tras retirar los residuos, la puerta cierra.", [ "No retiré nada de la guía" ])
    assert_equal [ "Tras retirar los residuos, pulsa el selector." ],
      removed.call("Tras retirar los residuos, pulsa el selector.", reported)
  end

  # Live 20261120T200327Z T5. The prompt asks for this sentence and the filter
  # deleted it: «retirar» is an operation verb, and the hypothesis does not
  # use «tras» or «después» in front of it.
  LIKELY_CAUSE = "Lo más probable es que retirar los residuos explique el cambio, ya que la hoja se trababa antes de completar el cierre."

  test "a reference filter keeps a hypothesis about an action the technician reported" do
    with_check_outcome_flag("true") do
      filtered = Rag::DocumentIdentityScope.unconfirmed_reference_filter(
        LIKELY_CAUSE, [], T5_QUESTION, technician_texts: [ T5_QUESTION ]
      )

      assert_empty filtered.removed
      assert_includes filtered.text, "explique el cambio"
    end
    with_check_outcome_flag("false") do
      filtered = Rag::DocumentIdentityScope.unconfirmed_reference_filter(
        LIKELY_CAUSE, [], T5_QUESTION, technician_texts: [ T5_QUESTION ]
      )

      assert_equal [ LIKELY_CAUSE ], filtered.removed
    end
  end

  test "a hypothesis that orders a new action is still removed" do
    with_check_outcome_flag("true") do
      reported = [ T5_QUESTION ]
      removed = lambda do |sentence|
        Rag::DocumentIdentityScope.unconfirmed_reference_filter(sentence, [], T5_QUESTION, technician_texts: reported).removed
      end

      assert_equal [ "Lo más probable es que debas retirar los residuos de la guía." ],
        removed.call("Lo más probable es que debas retirar los residuos de la guía.")
      assert_equal [ "Lo más probable es que sustituir el operador explique el cambio." ],
        removed.call("Lo más probable es que sustituir el operador explique el cambio.")
    end
  end

  test "a reference filter keeps an engineering review of the adjustment" do
    question = "KP-VS está en 2,5"
    kept = [
      "La revisión del ajuste corresponde a Ingeniería.",
      "El ajuste corresponde a Ingeniería.",
      "Corresponde a Ingeniería revisar el ajuste.",
      "Deriva el ajuste a Ingeniería."
    ]
    kept.each do |sentence|
      filtered = Rag::DocumentIdentityScope.unconfirmed_reference_filter(sentence, [ @up ], question)
      assert_equal sentence, filtered.text, sentence
      assert_empty filtered.removed, sentence
    end

    [
      "Ajusta KP-VS a 1,5.",
      "Haz el ajuste y la revisión del ajuste corresponde a Ingeniería.",
      "Cambia KP-VS y la revisión del ajuste corresponde a Ingeniería.",
      "La revisión del ajuste corresponde a Ingeniería; sube KP-VS a 4,0.",
      "La revisión del ajuste corresponde a Ingeniería, así que reinicia el variador.",
      "Déjalo en 3,5 mientras la revisión del ajuste corresponde a Ingeniería."
    ].each do |sentence|
      filtered = Rag::DocumentIdentityScope.unconfirmed_reference_filter(sentence, [ @up ], question)
      assert_equal [ sentence ], filtered.removed, sentence
    end
  end

  test "a reference filter still removes a terminal the question did not name" do
    question = "KP-VS está en 2,5"
    mixed = "La revisión del ajuste corresponde a Ingeniería y el borne es XQ7."
    filtered = Rag::DocumentIdentityScope.unconfirmed_reference_filter(mixed, [ @up ], question)
    assert_equal [ mixed ], filtered.removed

    foreign = "La borna de seguridad es XQ7."
    only = Rag::DocumentIdentityScope.unconfirmed_reference_filter(foreign, [ @up ], question)
    assert_equal [ foreign ], only.removed

    p28 = { content: "Falha de P28 - porta aberta.", metadata: { "page_number" => 24 } }
    line = "La línea P28 es la puerta."
    wrong = Rag::DocumentIdentityScope.unconfirmed_reference_filter(line, [ p28 ], question)
    assert_equal [ line ], wrong.removed
  end

  test "a reference filter keeps a reading the technician already stated" do
    chunk = { content: "El punto AB-1 figura en la tabla con +24 Vcc.", metadata: { "page_number" => 3 } }
    question = "¿Por qué ese punto?"
    reported = "Los 0 Vcc que reportaste en AB-1 dejan la causa abierta."
    texts = [ "medí 0 Vcc en AB\u20111" ]

    filtered = Rag::DocumentIdentityScope.unconfirmed_reference_filter(
      reported, [ chunk ], question, technician_texts: texts
    )
    assert_equal reported, filtered.text
    assert_empty filtered.removed

    invented = "AB-1 está en 24 Vcc."
    dropped = Rag::DocumentIdentityScope.unconfirmed_reference_filter(
      invented, [ chunk ], question, technician_texts: texts
    )
    assert_equal [ invented ], dropped.removed

    assigned = "AB-1 es la alimentación del circuito."
    function = Rag::DocumentIdentityScope.unconfirmed_reference_filter(
      assigned, [ chunk ], question, technician_texts: texts
    )
    assert_equal [ assigned ], function.removed
  end

  test "a reported measurement label cannot excuse an instruction or an unreported reading" do
    with_check_outcome_flag("true") do
      field = "Medición reportada: **-2 Vcc** en AB-1."
      question = "Con el equipo detenido medí -2 Vcc en AB-1."
      filtered = ->(text, report = question) { Rag::DocumentIdentityScope.unconfirmed_reference_filter(text, [], report) }

      assert_equal field, filtered.call(field).text
      [ field.sub("-2", "+2"), field.sub("AB-1", "AB-2"), field.sub(".", ", vuelve a medir en AB-1.") ].each do |changed|
        assert_equal [ changed ], filtered.call(changed).removed
      end
      assert_equal [ field ], filtered.call(field, "En AB-1 podrían ser -2 Vcc.").removed
    end
  end

  test "a quote removed with its sentence leaves the publication contract and the question stays" do
    sentence = "La línea P28 es la puerta."
    question = "¿Qué evento aparece en el historial?"
    answer = "Según la guía [1].\n\n#{sentence}\n\n#{question}"
    chunk = { content: "Falha de P28 - porta aberta.", metadata: { "page_number" => 24, "canonical_name" => "MCINV4" } }
    result = {
      answer: answer,
      companion_publication: { "quotes" => [ { "text" => sentence, "source" => 1 } ] }
    }
    service = BedrockRagService.allocate
    service.instance_variable_set(:@citation_processor, Bedrock::CitationProcessor.new)
    service.send(
      :filter_unconfirmed_reference!,
      result,
      citations: [ { content: chunk[:content], metadata: chunk[:metadata], location: nil } ],
      passages: nil,
      chunks: [ chunk ],
      question: "el display marca EA",
      locale: :es
    )

    assert_includes result[:answer], question
    assert_not_includes result[:answer], sentence
    assert_empty result[:companion_publication]["quotes"]
    assert_nil Rag::CompanionTurnPublication.after_guards(result[:answer], result[:companion_publication])
  end

  # A "¿" left in the prose is no reason to keep the reference. A follow-up
  # Ruby already decided is: it is appended after this filter.
  test "only a decided follow-up keeps the turn when the filter removed its cited sentence" do
    sentence = "La línea P28 es la puerta."
    chunk = { content: "Falha de P28 - porta aberta.", metadata: { "page_number" => 24, "canonical_name" => "MCINV4" } }
    run = lambda do |answer, decision|
      result = { answer: answer }
      service = BedrockRagService.allocate
      service.instance_variable_set(:@citation_processor, Bedrock::CitationProcessor.new)
      service.instance_variable_set(:@companion_followup, decision)
      with_check_outcome_flag("true") do
        service.send(
          :filter_unconfirmed_reference!, result,
          citations: [ { content: chunk[:content], metadata: chunk[:metadata], location: nil } ],
          passages: nil, chunks: [ chunk ], question: "No se mueve", locale: :es
        )
      end
      result
    end
    body = "Tomo que la puerta de cabina no se mueve.\n\n#{sentence}"

    prose = run.call("#{body}\n\n¿ves algún impedimento visible en el recorrido de la puerta de cabina?", nil)
    assert_equal :procedure_application, prose[:applicability_violation]

    decided = Rag::FollowupQuestion::Decision.new(
      question: "¿Ves algún impedimento visible en el recorrido de la puerta de cabina?", origin: "terreno", numbers: [], reason: nil
    )
    kept = run.call(body, decided)
    assert_nil kept[:applicability_violation]
    assert_includes kept[:answer], "no se mueve"
    assert_not_includes kept[:answer], sentence
  end

  private

  def assert_family(expected, row, chunks: [ @up ])
    answer, question, row_chunks = corpus_row(row, chunks)
    actual = classify(answer, chunks: row_chunks, question: question)
    if expected.nil?
      assert_nil actual, answer
    else
      assert_equal expected, actual, answer
    end
  end

  def corpus_row(row, chunks)
    return [ row, "que hago", chunks ] unless row.is_a?(Hash)

    [ row[:answer], row.fetch(:question, "que hago"), row.fetch(:chunks, chunks) ]
  end

  def classify(answer, chunks: [ @up ], question: "que hago")
    Rag::DocumentIdentityScope.unconfirmed_applicability_violation(answer, answer, chunks, question)
  end

  def basis(answer, chunks: [ @up ], question: "que hago")
    Rag::DocumentIdentityScope.unconfirmed_applicability_basis(answer, answer, chunks, question)
  end
end
