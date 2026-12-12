# frozen_string_literal: true

require "test_helper"

class Rag::CompanionClaimBackingTest < ActiveSupport::TestCase
  VF5_58 = "Las puertas se abrirán lentamente en la primera operación después de un fallo de alimentación " \
           "para verificar el paso libre. Solo es necesario realizar otra vez el autoajuste para la configuración " \
           "de los parámetros por defecto o cuando se realicen cambios como la conexión o desconexión de la fotocélula Fermator."
  VF5_54 = "54 Ajuste de la fuerza de reapertura. Girar hacia + para aumentar."
  ELEMONT = "Chapa nivel 3 sale de Com 18vdc, pasa por Dp3 y cruza PasCom 24V con un puente semicircular sin punto de unión. LC7 llega a Sp3."

  def sources(*contents)
    contents.each_with_index.map { |content, index| { "index" => index + 1, "content" => content, "applicability" => "compatible" } }
  end

  def call(text, *contents, technician: [])
    Rag::CompanionClaimBacking.call(text: text, sources: sources(*contents), technician_texts: technician)
  end

  test "the check review does not publish a quote that drops the following limit" do
    statement = "La primera indicación es medir el valor del control, pero solo si consta la prueba de protección."
    chunk = { content: "Manual de servicio. #{statement} Registre después el resultado." }
    render = ->(quote) { Rag::CompanionDirectAnswer.render_check_review(JSON.generate("source" => 1, "quote" => quote), [ chunk ]) }

    assert_equal "", render.call("La primera indicación es medir el valor del control")
    assert_equal "", render.call("medir el valor del control")
    assert_equal "«#{statement}» [1]", render.call(statement)
    carried = "medir el valor del control, pero solo si consta la prueba de protección"
    assert_includes render.call(carried), carried
  end

  test "a cited head is not the statement when the same sentence still limits it" do
    source = "Medir el valor del control, pero solo si consta la prueba de protección."
    kept = call("#{source} [1]", source)
    dropped = call("Medir el valor del control [1].", source)

    assert_includes kept.text, source
    assert_empty kept.removed
    assert_empty dropped.text
    assert_equal [ "unbacked_citation" ], dropped.removed.pluck("reason")
  end

  test "keeps a cited sentence that is a numbered fragment of its source" do
    source = "Si la entrada mide 0 V, la corrección documentada es reponer el conector y después verificar el cierre."
    text = "Si la entrada mide 0 V, la corrección documentada es reponer el conector [1]."
    result = call(text, source)

    assert_equal text, result.text
    assert_empty result.removed
  end

  test "drops a cited sentence that adds words around a source fragment" do
    source = "Si la entrada mide 0 V, la corrección documentada es reponer el conector y después verificar el cierre."
    text = "Recomendación: reponer el conector según el procedimiento de la empresa [1]."
    result = call(text, source)

    assert_empty result.text
    assert_equal [ "unbacked_citation" ], result.removed.pluck("reason")
  end

  test "a cited sentence that starts inside a fragment is not that statement" do
    source = "Si la entrada mide 0 V, la corrección documentada es reponer el conector y después verificar el cierre."
    text = "entrada mide 0 V, la corrección documentada [1]."
    result = call(text, source)

    assert_empty result.text
    assert_equal [ "unbacked_citation" ], result.removed.pluck("reason")
  end

  test "keeps a cited sentence with a literal quote of that source" do
    text = "Es esperado: «Las puertas se abrirán lentamente en la primera operación» [1]."
    result = call(text, VF5_58)

    assert_equal text, result.text
    assert_empty result.removed
  end

  test "keeps the marker that introduces the next cited sentence" do
    quote = "Las puertas se abrirán lentamente en la primera operación"
    result = call("Fue la primera. [1] la describe así: «#{quote}».", VF5_58)

    assert_equal "Fue la primera. [1] la describe así: «#{quote}».", result.text
    assert_empty result.removed
  end

  test "drops a cited paraphrase that adds a condition and keeps the rest" do
    text = "Si sigue abriendo despacio, lo documentado es repetir el autoajuste [1]. Mi lectura: la primera apertura lenta es esperable.\n\n¿Fue solo la primera?"
    result = call(text, VF5_58)

    assert_equal "Mi lectura: la primera apertura lenta es esperable.\n\n¿Fue solo la primera?", result.text
    assert_equal [ "unbacked_citation" ], result.removed.pluck("reason")
  end

  test "Fermator keeps the supported correction and only rejects alternatives that lost their referent" do
    # VF5, adjustment 54.
    supported = "La acción documentada es «Ajuste de la fuerza de reapertura. Girar hacia + para aumentar» [1]."
    unsupported = "Desconectar la entrada de reapertura también aumenta la fuerza [1]."
    dependent = "Por eso no recomiendo esa alternativa."
    named_rejection = "No recomiendo desconectar la entrada de reapertura en esta prueba."
    result = call([ supported, "#{unsupported} #{dependent}", named_rejection ].join("\n\n"), VF5_54)

    assert_equal "#{supported}\n\n#{named_rejection}", result.text
    assert_equal [ "unbacked_citation", "removed_antecedent" ], result.removed.pluck("reason")

    valid_antecedent = "El técnico propuso desconectar la entrada de reapertura."
    result = call([ supported, valid_antecedent, dependent ].join("\n\n"), VF5_54)

    assert_includes result.text, dependent
    assert_empty result.removed
  end

  test "a short definition backs only the complete cited table row with that label" do
    table = "| AX | Señal lista |\n| BX | Ciclo corto |\n| CX | Senal lista |"
    source = sources(table).sole.merge("companion_table" => %w[ax bx cx])
    claim = 'AX indica "SEÑAL LISTA" [1].'
    assert_equal claim, Rag::CompanionClaimBacking.call(text: claim, sources: [ source ], technician_texts: []).text

    [ claim.sub("AX", "BX"), claim.sub("AX", "CX"), claim.sub("SEÑAL LISTA", "LISTA") ].each do |unsupported|
      result = Rag::CompanionClaimBacking.call(text: unsupported, sources: [ source ], technician_texts: [])
      assert_empty result.text
    end
  end

  test "a one-character label does not back a direction" do
    result = call("Gira el potenciómetro #54 hacia el lado «+» [1].", VF5_54)

    assert_empty result.text
    assert_includes %w[unverified_quote unbacked_citation], result.removed.first["reason"]
  end

  test "drops a quote that omits its source condition" do
    result = call("«Es necesario realizar otra vez el autoajuste» [1].", VF5_58)

    assert_includes %w[unverified_quote unbacked_citation], result.removed.first["reason"]
  end

  CEA_P22 = "Lógica de nivel de señal (Figura 3):\nUna serie de seguridad es \"1\" si la tensión en el terminal " \
            "correspondiente es 24 Vcc, o \"0\" si la tensión en el terminal correspondiente es 0 Vcc."
  CEA_P75 = "| 77 | CSUI | Mando direccional de SUbir, independiente de SA | Movimiento | Mando de subir, activo aunque SA=0 |"
  CEA_T3 = "Según [2], \"si la tensión en el terminal correspondiente es 0 Vcc\" la serie vale 0, y con 24 Vcc vale 1."

  test "moves the number of a literal quote to the one other source that holds it" do
    result = call(CEA_T3, CEA_P22, CEA_P75)

    assert_equal CEA_T3.sub("[2]", "[1]"), result.text
    assert_empty result.removed
    assert_equal [ [ 2, 1 ] ], result.reattributed.map { |row| [ row["from"], row["to"] ] }
    assert result.to_h["changed"]
  end

  test "keeps the rejection when the quote is in several sources or drops its condition there" do
    several = call(CEA_T3, CEA_P22, CEA_P75, CEA_P22)
    dropped = call(CEA_T3.sub("\"si la", "\"la"), CEA_P22, CEA_P75)

    [ several, dropped ].each do |result|
      assert_empty result.text
      assert_equal [ "unverified_quote" ], result.removed.pluck("reason")
      assert_empty result.reattributed
    end
  end

  test "drops a citation to a missing source" do
    result = call("Mide continuidad entre #21 y #23 [31].", VF5_58)

    assert_equal "missing_source", result.removed.first["reason"]
  end

  test "drops an uncited attribution to the manual" do
    result = call("Según el manual, hay que cambiar la placa.", VF5_58)

    assert_equal "uncited_attribution", result.removed.first["reason"]
  end

  test "keeps a referral to the company's authorized procedure and drops one credited to the manufacturer" do
    referral = "Ese ajuste debe hacerse según el procedimiento autorizado de la empresa."
    credited = "Ese ajuste debe hacerse según el procedimiento autorizado del fabricante."

    assert_equal referral, call(referral, VF5_58).text
    assert_equal [ "uncited_attribution" ], call(credited, VF5_58).removed.pluck("reason")
  end

  test "keeps a literal bold quote and ignores a bold heading" do
    text = "**Qué revisar:**\n- **cruza PasCom 24V con un puente semicircular** [1]."
    result = call(text, ELEMONT)

    assert_equal text, result.text
  end

  test "drops a heading left without content" do
    result = call("**Pasos a seguir:**\n\n- Ajusta #54 hacia «+» [1].\n\n¿El LED está encendido?", VF5_54)

    assert_equal "¿El LED está encendido?", result.text
  end

  test "technician quotes are kept and do not back a citation" do
    text = "Dijiste que «no sé cuál es la Chapa nivel 3». El plano muestra que «LC7 llega a Sp3» [1]."
    kept = call(text, ELEMONT, technician: [ "No sé cuál es la Chapa nivel 3" ])
    dropped = call("Reemplaza Dp3, porque «no sé cuál es la Chapa nivel 3» [1].",
                   ELEMONT, technician: [ "No sé cuál es la Chapa nivel 3" ])

    assert_equal text, kept.text
    assert_equal "unbacked_citation", dropped.removed.first["reason"]
  end

  # Production case 105 (2026-12-11): «109-1012» joins the fault and subcode
  # the listing and the technician write apart. A label made only of labels
  # the source states is not a foreign one; a label beside them still is.
  test "a fault and subcode written together are the source's own labels" do
    listing = "**Fault 109 — Position**\n| 1012 | 77U/N active at same time | Both 77U/N active at same time | — | Locks elevator | Inspection mode or fault disappears |"
    joined = "Para 109-1012, el manual indica «Inspection mode or fault disappears» como condición para reanudar [1]."
    foreign = "Para 109-2023, el manual indica «Inspection mode or fault disappears» como condición para reanudar [1]."

    assert_equal joined, call(joined, listing, technician: [ "Veo la falla 109 subcódigo 1012." ]).text
    assert_equal "unbacked_residue", call(foreign, listing, technician: [ "Veo la falla 109 subcódigo 1012." ]).removed.first["reason"]
  end

  test "a label the technician dictated in lower case and a slash shorthand of the source are theirs" do
    listing = "**Fault 109 — Position**\n| 1012 | 77U/N active at same time | Both 77U/N active at same time | — | Locks elevator | Inspection mode or fault disappears |"
    technician = [ "Los dos leds están encendidos, la cabina está en el piso 3 de 6 pisos." ]
    both = "Ambos LED encendidos confirman que 77U y 77N están activas a la vez, lo que el manual define como «77U/N active at same time» [1]."
    other = "Ambos LED encendidos confirman que 77U y 77P están activas a la vez, lo que el manual define como «77U/N active at same time» [1]."

    assert_equal both, call(both, listing, technician: technician).text
    assert_equal "unbacked_residue", call(other, listing, technician: technician).removed.first["reason"]
  end

  test "a correct literal quote does not carry an identifier written beside it" do
    vf5 = "Comprobar la sensibilidad del potenciómetro de regulación de fuerza de re-apertura (#54)."
    result = call("«Comprobar la sensibilidad del potenciómetro de regulación» [1] y lleva #52 al máximo.", vf5)
    elemont = call("«LC7 llega a Sp3» [1], y también Sp9.", ELEMONT)

    assert_equal "unbacked_residue", result.removed.first["reason"]
    assert_equal "unbacked_residue", elemont.removed.first["reason"]
  end

  # Literal and backed, but not applicable to what the technician ruled out:
  # this check keeps it; applicability is the prompt's and the rubric's job.
  test "a correct literal quote with an inference beside it is kept" do
    sw4 = "ON: Máster. La unidad de control de la puerta ejecutará la instrucción directamente."
    text = "En modo Máster, «La unidad de control de la puerta ejecutará la instrucción directamente» [1], lo que explicaría la reapertura."
    result = call(text, sw4)

    assert_equal text, result.text
  end

  test "a quote that drops its source condition is removed with the reason" do
    source = "– En caso que el problema persista, desconectar la fotocélula y volver a pulsar el botón de TEST."
    dropped = call("Como el problema persiste, la guía indica «desconectar la fotocélula y volver a pulsar el botón de TEST» [1].", source)
    carried = call("En caso de que persista, la guía indica «desconectar la fotocélula y volver a pulsar el botón de TEST» [1].", source)

    assert_equal "unverified_quote", dropped.removed.first["reason"]
    assert_empty carried.removed
  end

  test "the captured reading requires the full condition from the cited table" do
    source = Rails.root.join("test/fixtures/field_companion/audit_20261113/kone_lwi_p38.txt").read
    technician = [ "Ingeniería me dice que marca 0." ]
    partial = "Un 0 en el paso 2 (6_75, carga cero) cae en la condición documentada: " \
      "«El sensor no está conectado o hay un espacio demasiado grande.» [1]"
    complete = "Ingeniería reportó un 0. «Si el valor es 0 => El sensor no está conectado o hay un espacio demasiado grande.» [1]"
    invented = "«Si el valor es 0 => El sensor no está conectado o tiene un cortocircuito.» [1]"

    assert_equal [ "unverified_quote" ], call(partial, source, technician: technician).removed.pluck("reason")
    assert_equal complete, call(complete, source, technician: technician).text
    assert_equal [ "unverified_quote" ], call(invented, source, technician: technician).removed.pluck("reason")
  end

  test "a bold question stays when the cited instruction after it has no quote" do
    latch = "Para decidir, necesito saber: **¿el contacto del cerrojo queda cerrado cuando la puerta está cerrada?** Si no cierra, revisa esa línea, como indica la fuente [1]."
    screen = "Para decidir, necesito saber: **¿el trinco queda cerrado?** Revisa el circuito, como indica la fuente [1]."
    brake = "¿El manual indica que el freno mide 12 V [1]?"

    kept = call(latch, "linha dos trincos")
    assert_includes kept.text, "¿el contacto del cerrojo queda cerrado cuando la puerta está cerrada?"
    assert_not_includes kept.text, "como indica la fuente"
    assert_equal [ "unbacked_citation" ], kept.removed.pluck("reason")

    paraphrased = call(screen, "linha dos trincos")
    assert_includes paraphrased.text, "¿el trinco queda cerrado?"
    assert_not_includes paraphrased.text, "como indica la fuente"

    dropped = call(brake, "linha dos trincos")
    assert_empty dropped.text
    assert_equal [ "unbacked_citation" ], dropped.removed.pluck("reason")
  end

  test "a period inside a quote and a decimal do not split sentences" do
    text = "Ver sección 5.8: «verificar el paso libre. Solo es necesario realizar otra vez el autoajuste» [1]."
    result = call(text, VF5_58)

    assert_equal text, result.text
  end

  test "what the technician cannot check is not handed back as a pending action" do
    turn = "No sé cómo identificar si está activada la entrada #21 ni cómo saber si hay un contacto cerrado entre #21 y #23. ¿Qué información necesitas de mí para orientar el caso?"
    text = <<~TEXT.strip
      **Resumen para derivar**

      - **Contaste:** no sabes identificar ni comprobar #21 ni el contacto entre 21 y 23.
      - **Comprobaste:** la fotocélula no está activada.
      - **Falta:**
        - Estado de #21, que no puedes comprobar con lo que tienes.
        - Ajuste de #54, sin revisar.
        - Confirmar si hay un contacto o puente entre 21 y 23 (observación visual).
    TEXT
    result = call(text, VF5_54, technician: [ turn ])

    assert_not_includes result.text, "Confirmar si hay un contacto"
    assert_includes result.text, "Estado de #21, que no puedes comprobar"
    assert_includes result.text, "**Comprobaste:** la fotocélula no está activada."
    assert_includes result.text, "Ajuste de #54, sin revisar."
    assert_equal [ "returns_unverifiable" ], result.removed.pluck("reason")
  end

  test "a component the technician cannot identify is not asked again in any equipment" do
    turn = "No sé identificar la Chapa nivel 3 en el tablero."
    text = "Identifica la Chapa nivel 3 en el tablero antes de seguir. Revisa si PasCom 24V llega al tablero.\n\n¿Puedes ubicar la Chapa nivel 3?"
    result = call(text, ELEMONT, technician: [ turn ])

    assert_equal "Revisa si PasCom 24V llega al tablero.", result.text
    assert_equal %w[returns_unverifiable returns_unverifiable], result.removed.pluck("reason")
  end

  test "an inline summary label does not hide a returned action" do
    turn = "No sé cómo identificar en el equipo cuál es la Chapa nivel 3. ¿Con lo que tenemos puedes decirme qué reemplazar?"
    text = <<~TEXT.strip
      - **Contó:** Sin mediciones. No puede identificar la Chapa nivel 3 en el equipo.
      - **Comprobado:** nada en terreno todavía.
      - **Falta:** ubicar la Chapa nivel 3 en el equipo, medir en terreno y relacionar esa chapa con la falta de respuesta a las llamadas.
    TEXT
    result = call(text, ELEMONT, technician: [ turn ])

    assert_not_includes result.text, "ubicar la Chapa nivel 3"
    assert_includes result.text, "No puede identificar la Chapa nivel 3 en el equipo."
    assert_includes result.text, "**Comprobado:** nada en terreno todavía."
    assert_equal [ "returns_unverifiable" ], result.removed.pluck("reason")
  end

  test "a later no does not keep an uncited documentation summary" do
    kept = call("El manual no da un valor.", VF5_54)
    quote = "Comprobar la sensibilidad del potenciómetro de regulación de fuerza de re-apertura (#54)"
    text = <<~TEXT.strip
      Lo siguiente es revisar el potenciómetro #54: «#{quote}» [1].

      **Resumen para derivar:**
      - **Respaldado por la documentación (fuente 3, pág. 12):** revisar #54, fotocélula no activada, obstrucción mecánica.
    TEXT
    result = call(text, quote)
    published = Rag::CompanionTurnPublication.call(text: result.text, sources: sources(quote))

    assert_equal "El manual no da un valor.", kept.text
    assert_includes result.text, "«#{quote}» [1]."
    assert_not_includes result.text, "Respaldado por la documentación"
    assert_not_includes result.text, "Resumen para derivar"
    assert_equal [ "uncited_attribution" ], result.removed.pluck("reason")
    assert published.accepted?, published.reasons.inspect
  end

  test "doubt about a value is still a check the technician can make" do
    result = call("Revisa el ajuste de #54.", VF5_54, technician: [ "No sé si #54 está bien ajustado." ])

    assert_equal "Revisa el ajuste de #54.", result.text
    assert_empty result.removed
  end

  test "a KP-VS comparison stays when the quote is in the same sentence" do
    quote = "En caso de ruido audible muy elevado: disminuya el valor del parámetro **\"KP-VS\"**, hasta el mínimo de [3,0]"
    source = "- #{quote}."
    together = "El KP-VS reportado de 2,5 ya está por debajo del mínimo de 3,0: «#{quote}» [1]."
    kept = call(together, source, technician: [ "KP-VS está en 2,5" ])

    assert_equal together, kept.text
    assert_empty kept.removed

    split = "El KP-VS reportado de 2,5 ya está por debajo del mínimo documentado de 3,0. «#{quote}» [1]."
    bound = call(split, source, technician: [ "KP-VS está en 2,5" ])

    assert_equal split, bound.text
    assert_empty bound.removed

    unbound = "El KP-VS reportado de 2,5 ya está por debajo del mínimo documentado de 3,5. «#{quote}» [1]."
    dropped = call(unbound, source, technician: [ "KP-VS está en 2,5" ])

    assert_equal [ "uncited_attribution" ], dropped.removed.pluck("reason")
    assert_includes dropped.text, "«#{quote}» [1]."
    assert_not_includes dropped.text, "documentado"
  end

  # Real Haiku output (haiku55_http kp3/kp4): the model copies the words of the
  # passage and drops the markdown emphasis the chunk keeps around «"KP-VS"».
  KPVS_CHUNK = "19.13 Ajuste del ruido en el motor de tracción — parámetro \"KP-VS\" en \"MENU PID\"\n\n" \
               "- En caso de ruido audible muy elevado: disminuya el valor del parámetro **\"KP-VS\"**, hasta el mínimo de [3,0]."

  test "a quote that drops the markdown emphasis of the chunk still verifies" do
    text = "Según [1], «En caso de ruido audible muy elevado: disminuya el valor del parámetro \"KP-VS\", hasta el mínimo de [3,0]».\n\n" \
           "La fuente no documenta qué hacer con un valor por debajo de 3,0. Lo que reporta no permite concluir la causa del ruido."
    result = call(text, KPVS_CHUNK, technician: [ "En el menú PID, KP-VS está en 2,5." ])

    assert_equal text, result.text
    assert_empty result.removed
  end

  test "a quote after an earlier clause that states the condition still verifies without the emphasis" do
    text = "Según la fuente, si el ruido audible es muy elevado, debe disminuir KP-VS hasta el mínimo de 3,0: " \
           "«disminuya el valor del parámetro \"KP-VS\", hasta el mínimo de [3,0]» [1]."
    result = call(text, KPVS_CHUNK, technician: [ "En el menú PID, KP-VS está en 2,5." ])

    assert_equal text, result.text
    assert_empty result.removed
  end

  # Real Haiku output (kp2, kp7): the numeric limit is quoted on its own and the
  # passage condition is quoted literally in the neighbouring sentence.
  test "a quote keeps its condition when the answer quotes that condition beside it" do
    after = "El ajuste llega hasta el mínimo documentado: «hasta el mínimo de [3,0]» [1]. " \
            "La fuente lo asocia a «En caso de ruido audible muy elevado» [1]."
    before = "La fuente lo asocia a «En caso de ruido audible muy elevado» [1]. " \
             "En ese caso, la fuente indica bajar el parámetro «hasta el mínimo de [3,0]» [1]."

    [ after, before ].each do |text|
      result = call(text, KPVS_CHUNK, technician: [ "En el menú PID, KP-VS está en 2,5." ])

      assert_equal text, result.text
      assert_empty result.removed
    end
  end

  test "a condition quoted beside the limit must be the condition of that passage" do
    text = "El ajuste llega hasta «hasta el mínimo de [3,0]» [1]. Se aplica «Si la tensión es 24 Vcc» [1]."
    result = call(text, KPVS_CHUNK, technician: [ "En el menú PID, KP-VS está en 2,5." ])

    assert_includes result.removed.pluck("sentence"), "El ajuste llega hasta «hasta el mínimo de [3,0]» [1]."
  end

  test "a condition sentence that is itself removed does not carry the limit" do
    text = "El manual dice «En caso de ruido audible muy elevado». El ajuste llega «hasta el mínimo de [3,0]» [1]."
    result = call(text, KPVS_CHUNK, technician: [ "En el menú PID, KP-VS está en 2,5." ])

    assert_equal [ "uncited_attribution", "unverified_quote" ], result.removed.pluck("reason")
    assert_empty result.text
  end

  # Real Haiku output (kp14, kp15): the reading goes in its own sentence, as the
  # prompt asks, and says «documentado». Its two numbers are the technician's
  # value and the limit that a kept sentence quotes with [1].
  KPVS_QUOTED = "Según [1], con «En caso de ruido audible muy elevado» hay que disminuir KP-VS «hasta el mínimo de [3,0]»."
  KPVS_TECHNICIAN = [ "En el menú PID, KP-VS está en 2,5." ].freeze

  test "a comparison of the reported value with a limit quoted in the answer is not an uncited attribution" do
    [ "Tu valor, 2,5, está por debajo de ese mínimo documentado.",
      "Su KP-VS está en 2,5, por debajo de ese mínimo documentado de 3,0." ].each do |reading|
      text = "#{KPVS_QUOTED}\n\n#{reading} Por eso no puedo darte otro valor."
      result = call(text, KPVS_CHUNK, technician: KPVS_TECHNICIAN)

      assert_equal text, result.text, reading
      assert_empty result.removed, reading
    end
  end

  test "a comparison that comes first keeps the limit quote that only survives with the condition of a later sentence" do
    comparison = "Con KP-VS en 2,5, el valor ya está por debajo del mínimo documentado."
    limit = "La fuente indica disminuir el parámetro \"hasta el mínimo de [3,0]\" [1]."
    condition = "Lo reportado coincide con la condición \"En caso de ruido audible muy elevado\" [1]."
    text = "#{comparison} #{limit}\n\n#{condition}"
    result = call(text, KPVS_CHUNK, technician: KPVS_TECHNICIAN)

    assert_equal text, result.text
    assert_empty result.removed

    forged = text.sub("hasta el mínimo de [3,0]", "hasta el mínimo de [4,0]")
    dropped = call(forged, KPVS_CHUNK, technician: KPVS_TECHNICIAN)

    assert_includes dropped.removed.pluck("sentence"), comparison
    assert_not_includes dropped.text, "documentado"
  end

  test "a sentence that points at a limit no kept quote carries leaves with it" do
    quote = "En caso de ruido audible muy elevado: disminuya el valor del parámetro **\"KP-VS\"**, hasta el mínimo de [3,0]"
    # live w1 guion 3 T2: the quote left for dropping its condition.
    text = "Ingeniería leyó 2,5. La fuente indica que hay que disminuir KP-VS «hasta el mínimo de [3,0]» [1]. " \
      "Esa lectura está por debajo de ese mínimo. Conviene que Ingeniería confirme qué valor quedó cargado."
    result = call(text, "- #{quote}.", technician: [ "Ingeniería leyó KP-VS en 2,5." ])

    assert_equal [ "unverified_quote", "dangling_limit" ], result.removed.pluck("reason")
    assert_not_includes result.text, "ese mínimo"
    assert_includes result.text, "Conviene que Ingeniería confirme"

    kept = call("La fuente indica «#{quote}» [1]. Esa lectura está por debajo de ese mínimo.", "- #{quote}.",
      technician: [ "Ingeniería leyó KP-VS en 2,5." ])
    assert_includes kept.text, "ese mínimo"
    assert_empty kept.removed.pluck("reason") & [ "dangling_limit" ]
  end

  test "a comparison keeps a negated order and the second person of the verb" do
    [ "Con KP-VS en 2,5, el valor ya está por debajo del mínimo que documenta la fuente, así que no hay respaldo para bajarlo más.",
      "Con KP-VS en 2,5 ya estás por debajo del mínimo que documenta la fuente." ].each do |reading|
      text = "#{KPVS_QUOTED}\n\n#{reading}"
      result = call(text, KPVS_CHUNK, technician: KPVS_TECHNICIAN)

      assert_equal text, result.text, reading
    end
    exact = "Con KP-VS en 3,0 ya estás en el mínimo que documenta la fuente. #{KPVS_QUOTED}"
    assert_equal exact, call(exact, KPVS_CHUNK, technician: [ "En el menú PID, KP-VS está en 3,0." ]).text
  end

  test "a documented-limit sentence stays removed when its numbers are not bound to the answer" do
    {
      "foreign limit" => "Tu valor, 2,5, está por debajo del mínimo documentado de 3,5.",
      "no reported value" => "El valor queda por debajo del mínimo documentado de 3,0.",
      "an order" => "Tu valor, 2,5, está por debajo del mínimo documentado, bájalo a 3,0."
    }.each do |label, reading|
      result = call("#{KPVS_QUOTED}\n\n#{reading}", KPVS_CHUNK, technician: KPVS_TECHNICIAN)

      assert_equal [ "uncited_attribution" ], result.removed.pluck("reason"), label
    end
  end

  test "the same comparison is removed when no sentence of the answer quotes the limit" do
    result = call("Tu valor, 2,5, está por debajo de ese mínimo documentado.", KPVS_CHUNK, technician: KPVS_TECHNICIAN)

    assert_equal [ "uncited_attribution" ], result.removed.pluck("reason")
  end

  test "a measured reading keeps its range when the citation is inside the same clause" do
    sentence = "Mi lectura: 7 mA cae en el rango 6-8 que la fuente indica para carga cero [1], así que la condición queda cumplida."
    source = "Compruebe que LOP-CB muestre el valor entre 6-8."
    kept = call(sentence, source, technician: [ "ahora marca 7 mA" ])
    heading = call("Apartado en curso: «Carga cero» [1].", "Carga cero\n#{source}", technician: [ "ahora marca 7 mA" ])

    invented = call(
      "Mi lectura: 7 mA y el umbral 99 bar que la fuente indica [1].",
      source, technician: [ "ahora marca 7 mA" ]
    )

    assert_includes kept.text, "rango 6-8"
    assert_includes kept.text, "carga cero"
    assert_not_includes kept.text, "[1]"
    assert_equal [ "unbacked_citation" ], kept.removed.pluck("reason")
    assert_not_includes heading.text, "Carga cero"
    assert_not_includes invented.text, "99"
  end

  test "a reported measurement stays when its sentence cites without a literal quote" do
    sentence = "Buena noticia: al conectar el sensor, 6_75 pasó de 0 a 7 mA, y el rango pedido en el paso 2 es 6-8 mA [1]."
    source = "Compruebe que el valor esté entre 6-8. Si el valor es 0 => el sensor no está conectado."
    kept = call(sentence, source, technician: [ "Lo conecté y ahora marca 7 mA." ])
    dropped = call(sentence, source)

    assert_includes kept.text, "al conectar el sensor"
    assert_includes kept.text, "7 mA"
    assert_not_includes kept.text, "[1]"
    assert_equal [ "unbacked_citation" ], kept.removed.pluck("reason")
    assert_equal [ "unbacked_citation" ], dropped.removed.pluck("reason")
    assert_not_includes dropped.text, "conectar"
  end

  test "a quote that leaves out the condition of the passage is still dropped" do
    text = "Con KP-VS en 3,0 ya estás en el mínimo que indica la fuente: " \
           "«disminuya el valor del parámetro \"KP-VS\", hasta el mínimo de [3,0]» [1]."
    result = call(text, KPVS_CHUNK, technician: [ "En el menú PID, KP-VS está en 3,0." ])

    assert_equal [ "unverified_quote" ], result.removed.pluck("reason")
  end
  test "a judgment joined to a backed fragment by a colon leaves the fragment cited" do
    source = "Para esta comprobación, registra la tensión entre los bornes J7-4 (señal) y J7-9 (común) justo antes de que se detenga la compuerta."
    technician = [ "Medí 23,8 Vcc entre J7-4 y J7-9 justo antes de que se detuviera la compuerta. ¿Era ese el punto que me pedías?" ]
    joined = call("Sí, es el punto pedido: J7-4 (señal) y J7-9 (común), justo antes de que se detenga la compuerta [1].", source, technician:)
    invented = call("Sí, es el punto pedido: la compuerta se detiene por falla del encoder [1].", source, technician:)
    heading = call("Apartado en curso: «Para esta comprobación» [1].", source, technician:)

    assert_equal "Sí, es el punto pedido. J7-4 (señal) y J7-9 (común), justo antes de que se detenga la compuerta [1].", joined.text
    assert_equal [ "split_judgment" ], joined.removed.pluck("reason")
    assert_empty invented.text
    assert_empty heading.text
  end

  CODE_LIST = "Listado de códigos de error.\n| Código | Descripción | Acción |\n" \
              "| E1 | Cerradura de puerta de cabina abierta, detiene el ascensor | Cerrar puerta de cabina |\n" \
              "| E2 | Cerradura de puerta abierta, detiene el ascensor | Cerrar Cerradura |"
  CODE_DEFINITION = "E2 indica «Cerradura de puerta abierta, detiene el ascensor» [1]."

  test "a short cell is the row's statement when the sentence or the cited one before names its code" do
    named = call("Para E2, el listado indica «Cerrar Cerradura» como condición para reanudar [1].", CODE_LIST)
    plain = call("Para E2, el listado indica «Cerrar Cerradura» [1].", "Fallas\nE2 Cerradura de puerta abierta Cerrar Cerradura")
    after = call("#{CODE_DEFINITION} El código no dice qué puerta. La acción listada es «Cerrar Cerradura» [1].", CODE_LIST)
    next_paragraph = call("#{CODE_DEFINITION}\n\nLa acción listada es «Cerrar Cerradura» [1].", CODE_LIST)

    [ named, plain, after, next_paragraph ].each do |result|
      assert_empty result.removed
      assert_includes result.text, "«Cerrar Cerradura»"
    end
  end

  test "a short cell stays unbacked without its code or under another code" do
    unnamed = call("La acción listada es «Cerrar Cerradura» [1].", CODE_LIST)
    other_row = call("Para E1, el listado indica «Cerrar Cerradura» [1].", CODE_LIST)
    other_lead = call("E1 indica «Cerradura de puerta de cabina abierta, detiene el ascensor» [1]. La acción es «Cerrar Cerradura» [1].", CODE_LIST)
    other_cell = call("Para E2, el listado indica «Cerrar puerta» [1].", CODE_LIST)

    [ unnamed, other_row, other_cell ].each { |result| assert_equal [ "unbacked_citation" ], result.removed.pluck("reason") }
    assert_equal [ "La acción es «Cerrar Cerradura» [1]." ], other_lead.removed.pluck("sentence")
  end

  # The pilot's V3F16L list (2026-12-10) titles each code in a heading before
  # its subcode rows.
  HEADED_CODES = "### Fault 102 — Drive Overcurrent\n" \
                 "| 2001 | Peak value over limit | Overcurrent | By hw | Stops immediately |\n" \
                 "### Fault 103 — Drive Overvoltage\n| 3001 | DC link over limit | Overvoltage | By hw | Stops immediately |"

  test "a heading keyed by the named code backs its short title" do
    result = call("El código 102 corresponde a sobrecorriente del variador: «Drive Overcurrent» [1].", HEADED_CODES)

    assert_empty result.removed
    assert_includes result.text, "«Drive Overcurrent»"
  end

  test "a heading backs its title only under its own code" do
    other = call("El código 103 corresponde a «Drive Overcurrent» [1].", HEADED_CODES)
    unnamed = call("El variador muestra una sobrecorriente: «Drive Overcurrent» [1].", HEADED_CODES)

    [ other, unnamed ].each { |result| assert_equal [ "unbacked_citation" ], result.removed.pluck("reason") }
  end

  # Live replay 2026-12-12, kone_103_1002: the draft named the code, quoted
  # the cause, and then the row's three-word test cell, numbered with the
  # listing's header chunk. The cell was removed as an unverified quote.
  DRIVE_ROWS = "### Fault 103 — Braking resistor\n" \
               "| 1002 | Braking resistor broken | Braking resistor broken or braking transistor broken | By hw | Stops immediately | — | Disconnect braking resistor |\n" \
               "### Fault 107 — LWD\n| 2008 | lwd out of range | Not adjusted or missing | By comparing | Inhibits next start | — | Disconnect lwd |"
  DRIVE_HEAD = "Fault codes of the drive. Each fault lists its subcodes."
  DRIVE_LEAD = "El código 103 con 1002 es «Braking resistor broken» [1]. " \
               "La causa que indica el manual es «Braking resistor broken or braking transistor broken» [1]."
  DRIVE_TEST = "Como prueba de esa falla, el manual indica «Disconnect braking resistor»"

  test "a short cell keeps the row's lead across a cited sentence that names no other label" do
    result = call("#{DRIVE_LEAD} #{DRIVE_TEST} [1].", DRIVE_ROWS)

    assert_empty result.removed
    assert_includes result.text, "#{DRIVE_TEST} [1]."
  end

  test "a short cell numbered with another source moves to the one that holds its row" do
    result = call("#{DRIVE_LEAD}\n\n#{DRIVE_TEST} [2].", DRIVE_ROWS, DRIVE_HEAD)

    assert_empty result.removed
    assert_includes result.text, "#{DRIVE_TEST} [1]."
    assert_equal [ [ 2, 1 ] ], result.reattributed.map { |row| [ row["from"], row["to"] ] }
  end

  test "another label or another source starts a new lead for a short cell" do
    other_label = call("#{DRIVE_LEAD} El 2008 es «lwd out of range» [1]. #{DRIVE_TEST} [1].", DRIVE_ROWS)
    other_source = call("#{DRIVE_LEAD} El listado «lists its subcodes» por cada falla [2]. #{DRIVE_TEST} [1].", DRIVE_ROWS, DRIVE_HEAD)
    unnamed = call("La causa que indica el manual es «Braking resistor broken or braking transistor broken» [1]. #{DRIVE_TEST} [2].",
      DRIVE_ROWS, DRIVE_HEAD)

    assert_equal [ "#{DRIVE_TEST} [1]." ], other_label.removed.pluck("sentence")
    assert_includes other_source.removed.pluck("sentence"), "#{DRIVE_TEST} [1]."
    assert_equal [ "#{DRIVE_TEST} [2]." ], unnamed.removed.pluck("sentence")
  end

  # Live replay 2026-12-11, where_contact_unindexed: both sentences named the
  # missing plan and were dropped as attributions to the manual.
  MPX_LISTING = "| E2 | Cerradura de puerta dañada | Cerrar Cerradura |"
  MPX_REPORT = [ "Es una MPX-90. En el historial aparece E2 dos veces en el piso 3.", "¿Dónde aparece el contacto?" ].freeze

  test "a sentence naming the missing reference attributes nothing to the manual" do
    [
      "Para ubicarlo hace falta el plano o la sección de cerraduras de puerta de piso del manual, que no está en este caso.",
      "Para ubicarlo faltan el plano o la sección de cableado de puertas del piso 3 del MPX-90, que deberías consultar en la documentación de la empresa."
    ].each do |sentence|
      result = call("No lo indica el listado de fallas. #{sentence}", MPX_LISTING, technician: MPX_REPORT)

      assert_empty result.removed, sentence
      assert_includes result.text, sentence
    end
  end

  test "a missing reference still needs a citation for what it adds" do
    terminal = call("Según el manual hace falta el plano del borne X3-13.", MPX_LISTING, technician: MPX_REPORT)
    quoted = call("Hace falta la sección del manual que dice «Cerrar Cerradura».", MPX_LISTING, technician: MPX_REPORT)

    assert_equal [ "uncited_attribution" ], terminal.removed.pluck("reason")
    assert_not_empty quoted.removed
  end
end
