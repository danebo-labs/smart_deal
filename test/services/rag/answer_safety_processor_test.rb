# frozen_string_literal: true

require "test_helper"

class Rag::AnswerSafetyProcessorTest < ActiveSupport::TestCase
  # Expected user-facing strings are pulled from I18n so this source file stays
  # ASCII while still asserting the exact localized copy.
  def t(key, **opts)
    I18n.t("rag.#{key}", locale: :es, **opts)
  end

  test "renders both internal field-verification spellings and data absence" do
    answer = <<~TEXT
      Torque: DATA_NOT_AVAILABLE.
      Conexion: REQUIRE_FIELD_VERIFICATION.
      Diagrama: REQUIRES_FIELD_VERIFICATION.
    TEXT

    rendered = processor.call(answer, evidence: [])

    assert_no_match(/DATA_NOT_AVAILABLE|REQUIRES?_FIELD_VERIFICATION/, rendered)
    assert_includes rendered, t("data_not_available")
    assert_equal "Ese dato no aparece en los fragmentos de manual recuperados para esta consulta.", t("data_not_available")
    assert_equal "That information is not in the manual excerpts retrieved for this question.",
                 I18n.t("rag.data_not_available", locale: :en)
    assert_equal 2, rendered.scan(t("requires_field_verification")).size
  end

  test "ignores legacy citation values that do not carry chunk content" do
    assert_equal "Test answer", processor.call("Test answer", evidence: [ "manual.pdf" ])
  end

  test "removes a statement containing identifiers absent from evidence" do
    answer = "La fotocelula se conecta a XSSC y XSSH2.\nConservar esta advertencia."
    evidence = [ { content: "La conexion documentada corresponde a B8." } ]

    rendered = processor.call(answer, evidence: evidence)

    assert_not_includes rendered, "XSSC"
    assert_not_includes rendered, "XSSH2"
    assert_includes rendered, t("unsupported_identifier")
    assert_includes rendered, "Conservar esta advertencia"
  end

  test "preserves supported connector terminal and LED identifiers" do
    answer = "XP31 enlaza CN-112.SC con CN-109.CC y C2. Los LED D8, DL27, L9 y T4 estan identificados."
    evidence = [ { content: "XP31 CN-112.SC CN-109.CC C2 D8 DL27 L9 T4" } ]

    assert_equal answer, processor.call(answer, evidence: evidence)
  end

  test "detects when an answer requires evidence fallback" do
    assert Rag::AnswerSafetyProcessor.requires_evidence?("El LED D8 encendido.")
    assert Rag::AnswerSafetyProcessor.requires_evidence?("La alimentacion es 220 V.")
    assert_not Rag::AnswerSafetyProcessor.requires_evidence?("No hay informacion suficiente.")
  end

  test "fails closed when a technical generative answer has no cited evidence" do
    rendered = processor.call(
      "La alimentacion documentada es 220 V.",
      evidence: [],
      require_cited_evidence: true
    )

    assert_equal t("uncited_technical_answer"), rendered
    assert_not_includes rendered, "220 V"
  end

  test "preserves a substantive summary answer without technical tokens even without a citation" do
    # F3 acotado: fail-closed only fires on evidence-sensitive claims. A plain
    # summary/abstention is delivered as-is instead of being destroyed.
    answer = "El manual describe el sistema de seguridad."

    assert_equal answer, processor.call(answer, evidence: [], require_cited_evidence: true)
  end

  test "allows an explicit absence marker without a citation" do
    rendered = processor.call("DATA_NOT_AVAILABLE", evidence: [], require_cited_evidence: true)

    assert_equal t("data_not_available"), rendered
  end

  test "allows a technical generative answer when cited evidence is present" do
    answer = "La alimentacion documentada es 220 V."
    evidence = [ { content: "FOTOCELULA 220 V" } ]

    assert_equal answer, processor.call(answer, evidence: evidence, require_cited_evidence: true)
  end

  test "degrades the whole claim when known and unknown identifiers are mixed" do
    answer = "La conexion es B8, no B7."
    evidence = [ { content: "EPC se conecta en B8." } ]

    rendered = processor.call(answer, evidence: evidence)

    assert_not_includes rendered, "B7"
    assert_not_includes rendered, "B8"
    assert_includes rendered, t("unsupported_identifier")
  end

  test "rejects a component connector pair that does not share an evidence fragment" do
    answer = "EPC se conecta a B7."
    evidence = [ { content: "EPC se conecta a B8.\nPRESOSTATO se conecta a B7." } ]

    rendered = processor.call(answer, evidence: evidence)

    assert_not_includes rendered, "EPC se conecta a B7"
    assert_includes rendered, t("unsupported_connection")
  end

  test "preserves an explicitly documented component connector pair" do
    answer = "EPC se conecta a B8."
    evidence = [ { content: "EPC se conecta a B8." } ]

    assert_equal answer, processor.call(answer, evidence: evidence)
  end

  test "a series wiring between named terminals backs the connection of those terminals" do
    evidence = [ { content: "Los contactos de cerradura CP1 a CP6 van en serie entre los bornes X3-13 y X3-14 de la placa." } ]
    answer = "Los contactos CP1 a CP6 están conectados en serie entre X3-13 y X3-14."
    invented = "CP7 está conectado al borne X3-13."

    assert_equal answer, processor.call(answer, evidence: evidence)
    assert_includes processor.call(invented, evidence: evidence), t("unsupported_connection")
  end

  # The companion conversation drops an unsupported claim without the note
  # that explains it: the note reads to the technician as filler.
  test "a companion turn omits a rejected connection claim instead of explaining it" do
    evidence = [ { content: "Los contactos de cerradura CP1 a CP6 van en serie entre los bornes X3-13 y X3-14 de la placa." } ]
    answer = "Revise los contactos de cerradura.\nCP7 está conectado al borne X3-13.\n"

    rendered = processor.call(answer, evidence: evidence, omit_rejected: true)
    assert_equal "Revise los contactos de cerradura.\n", rendered
    assert_not_includes rendered, t("unsupported_connection")
  end

  # Replay 2026-12-11: omitting every rejected claim left nothing and the turn
  # abstained with «No pude preparar…». The note keeps the turn.
  test "a companion turn keeps the note when every claim is rejected" do
    evidence = [ { content: "Los contactos de cerradura CP1 a CP6 van en serie entre los bornes X3-13 y X3-14 de la placa." } ]
    answer = "CP7 está conectado al borne X3-13.\n"

    rendered = processor.call(answer, evidence: evidence, omit_rejected: true)
    assert_includes rendered, t("unsupported_connection")
  end

  test "the joined absence sentinels are not treated as connector components" do
    answer = "El conector documentado es XQ22 — DATA_NOT_AVAILABLE REQUIRES_FIELD_VERIFICATION."
    evidence = [ { content: "El conector documentado es XQ22." } ]

    rendered = processor.call(answer, evidence: evidence)

    assert_includes rendered, "XQ22"
    assert_includes rendered, t("data_not_available")
    assert_includes rendered, t("requires_field_verification")
    assert_not_includes rendered, t("unsupported_connection")
  end

  test "does not treat search aliases as component connector evidence" do
    rendered = processor.call(
      "CERROJOS CABINA se conectan a B8.",
      evidence: [
        {
          content: <<~TEXT
            [SEARCH_ALIASES: B8, CERROJOS CABINA]
            | EPC | SERIE CERROJOS CABINA |
            | B8 | ACUNAMIENTO, AFLOJA CABLES |
          TEXT
        }
      ]
    )

    assert_not_includes rendered, "CERROJOS CABINA se conectan a B8"
    assert_includes rendered, t("unsupported_connection")
  end

  test "preserves citation markers when degrading an unsupported claim" do
    rendered = processor.call(
      "DL27 se enciende durante un fallo[1].",
      evidence: [ { content: "El esquema identifica DL27." } ]
    )

    assert_includes rendered, "#{t('undocumented_led_logic', identifier: 'DL27')}[1]"
  end

  test "degrades invented LED state while preserving a documented state" do
    unsupported = processor.call(
      "DL27 se enciende durante un fallo.",
      evidence: [ { content: "El esquema identifica DL27." } ]
    )
    supported = processor.call(
      "DL27 se enciende durante un fallo.",
      evidence: [ { content: "DL27 se enciende durante un fallo." } ]
    )

    assert_equal "#{t('undocumented_led_logic', identifier: 'DL27')}\n", unsupported
    assert_equal "DL27 se enciende durante un fallo.", supported
  end

  test "degrades an unsupported limiter overload characterization" do
    rendered = processor.call(
      "El limitador D8 protege contra sobrecarga.",
      evidence: [ { content: "Dispositivo de seguridad: limitador D8." } ]
    )

    assert_not_includes rendered, "sobrecarga"
    assert_includes rendered, t("unsupported_device_function")
  end

  # F3 regression: MR08 fotocelulas SCI -- CN-112.SC / CN-109.CC are documented on
  # page 22. Validation against the retrieved chunks (not only native citations)
  # must keep the correct identifiers instead of falsely rejecting them.
  test "preserves documented MR08 connectors validated against retrieved chunks" do
    answer = "En MR08, las fotocelulas SCI se conectan en CN-112.SC y CN-109.CC."
    evidence = [ { content: "Las fotocelulas SCI se conectan en CN-112.SC y CN-109.CC." } ]

    assert_equal answer, processor.call(answer, evidence: evidence, require_cited_evidence: true)
  end

  # F3 regression: TOKIBAT -- degrading the DL27 logic line must not leave the
  # "Cuando se enciende:" heading orphaned with no body beneath it.
  test "removes an orphaned heading left without a body" do
    answer = "DL27 esta identificado en el esquema.\n\n**Cuando se enciende:**\n"
    evidence = [ { content: "El esquema identifica DL27." } ]

    rendered = processor.call(answer, evidence: evidence)

    assert_includes rendered, "DL27 esta identificado en el esquema."
    assert_not_includes rendered, "Cuando se enciende"
  end

  test "keeps a trailing bold question that asks for the console event" do
    answer = "La foto no muestra un código legible. Antes de medir, necesito saber:\n\n" \
      "**¿Qué código o evento muestra la consola cuando la puerta del piso 3 cierra y vuelve a abrir?**\n"
    evidence = [ { content: "Señales de reapertura en la LCB_II." } ]

    rendered = processor.call(answer, evidence: evidence, require_cited_evidence: true)

    assert_includes rendered, "¿Qué código o evento muestra la consola cuando la puerta del piso 3 cierra y vuelve a abrir?"
  end

  test "keeps a heading that still has a documented body beneath it" do
    answer = "Estado documentado:\nDL27 se enciende durante un fallo."
    evidence = [ { content: "DL27 se enciende durante un fallo." } ]

    rendered = processor.call(answer, evidence: evidence)

    assert_includes rendered, "Estado documentado:"
    assert_includes rendered, "DL27 se enciende durante un fallo."
  end

  test "a trailing orphan header is still pruned when an absence paragraph follows" do
    answer = "La etiqueta ZR7-K1 está documentada.\n\n**Condición restante:**\n\nDATA_NOT_AVAILABLE"
    evidence = [ { content: "La etiqueta ZR7-K1 está documentada." } ]

    rendered = processor.call(answer, evidence: evidence)

    assert_includes rendered, "ZR7-K1"
    assert_not_includes rendered, "Condición restante"
    assert_includes rendered, t("data_not_available")
  end

  # altius_d9_d10: "indica"/"señala" alone name a documented series/label
  # attribution, not ON/OFF logic, so the guard must not fire on them even
  # without a state term in the evidence.
  test "preserves a series/label attribution using indica without a state term" do
    answer = "D10 indica la SERIE SEGURIDAD CABINA."
    evidence = [ { content: "D9 | SERIE SEGURIDADES HUECO\nD10 | SERIE SEGURIDAD CABINA" } ]

    assert_equal answer, processor.call(answer, evidence: evidence)
  end

  test "keeps a quoted source line that only denies a connection" do
    quote = "Quando falha de P28 - porta aberta - revisar linha dos trincos"
    answer = "Según [1], «#{quote}». Las fuentes no la conectan con la puerta de cabina. ¿la puerta se mueve o no se mueve?"
    evidence = [ { content: quote } ]

    assert_equal answer, processor.call(answer, evidence: evidence, require_cited_evidence: true)
  end

  test "keeps a fault translation whose line list includes a signal named like an LED" do
    answer = '**EA** indica "Falha de sinais": fallo en las líneas START, RED, T100, P28 y BKF [1].'
    evidence = [ { content: "| EA | Falha de sinais | START, RED, T100, P28 y BKF |" } ]

    assert_equal answer, processor.call(answer, evidence: evidence)
  end

  test "a code list the evidence does not hold still needs support for the LED state" do
    answer = "DL27, K3 y RUN indican que se enciende en fallo."
    evidence = [ { content: "| K3 | relé de marcha | RUN |" } ]

    assert_not_equal answer, processor.call(answer, evidence: evidence)
  end

  test "still degrades an indica claim when it is paired with a state term and unsupported" do
    rendered = processor.call(
      "DL27 indica que se enciende en fallo.",
      evidence: [ { content: "El esquema identifica DL27." } ]
    )

    assert_includes rendered, t("undocumented_led_logic", identifier: "DL27")
  end

  # thyssen_e_led negative control: an assertive normal/fault attribution
  # without documented evidence must still be blocked.
  test "uso normal is ordinary wording and estado normal still needs evidence" do
    assert_not Rag::AnswerSafetyProcessor.requires_evidence?("que el EA no vuelva en uso normal")
    # Pilot trace 2026-12-12 (case 106, turn 500): the name of the mode the
    # prompt itself uses was read as a state without evidence.
    assert_not Rag::AnswerSafetyProcessor.requires_evidence?("Vuelva el ascensor a funcionamiento normal y observe el display")
    assert_not Rag::AnswerSafetyProcessor.requires_evidence?("Return the lift to normal operation and watch the display")
    assert Rag::AnswerSafetyProcessor.requires_evidence?("el contacto queda en estado normal")
  end

  test "still degrades an unsupported assertive normal/fault attribution using señala" do
    rendered = processor.call(
      "L9 señala fallo cuando ocurre una avería.",
      evidence: [ { content: "El esquema identifica L9." } ]
    )

    assert_includes rendered, t("undocumented_led_logic", identifier: "L9")
  end

  # tokibat_dl27 negative control: a bare state-verb assertion is unaffected
  # by the indica/señala carve-out and stays blocked.
  test "still degrades a bare state-verb assertion with no evidence" do
    rendered = processor.call(
      "DL27 se enciende cuando ocurre un fallo.",
      evidence: [ { content: "El esquema identifica DL27." } ]
    )

    assert_includes rendered, t("undocumented_led_logic", identifier: "DL27")
  end

  # edel_k2_c2 (12-case rubric): the connection-claim guard treated the board's
  # own model name and a "(SERIE ...)" category label as unsupported wired
  # "components" of the connector they were merely mentioned alongside,
  # intermittently destroying a correct answer depending on phrasing.
  test "preserves a connector line that only mentions the board's own model name" do
    answer = "En el diagrama EDEL-K2, el bloque de terminales C2 muestra las siguientes posiciones de terminal: 37, 38, 41."
    evidence = [ { content: "C2 (red border) — terminal positions labeled: 37, 38, 41." } ]

    assert_equal answer, processor.call(answer, evidence: evidence)
  end

  test "preserves a connector line naming a documented SERIE category label" do
    answer = "41 (SERIE CERROJOS CABINA) si aparece como terminal en el bloque C2."
    evidence = [ { content: "C2 (red border) — terminal positions labeled: 37, 38, 41.\n| 41 | SERIE CERROJOS CABINA |" } ]

    assert_equal answer, processor.call(answer, evidence: evidence)
  end

  # Mandatory negative control: the SERIE-label and digit-code carve-outs must
  # not open a hole for a genuinely invented connector/component pairing.
  test "still rejects an invented connector pairing despite the SERIE/digit carve-outs" do
    answer = "EPC se conecta a B7 (SERIE PRUEBAS)."
    evidence = [ { content: "EPC se conecta a B8.\nPRESOSTATO se conecta a B7." } ]

    rendered = processor.call(answer, evidence: evidence)

    assert_not_includes rendered, "EPC se conecta a B7"
    assert_includes rendered, t("unsupported_connection")
  end

  # mr08_sci (12-case rubric): the blanket digit exclusion added for the
  # EDEL-K2 board-name carve-out also threw out pin labels enumerated
  # alongside a connector (PC3..PC7), leaving no evidenced "component" for
  # the C1/C2 pins in the same sentence and destroying a fully-evidenced
  # connector/series line. The carve-out is now scoped to hyphenated model
  # designations (EDEL-K2), not any digit-bearing code.
  test "preserves a connector line whose pin enumeration includes digit-bearing pin labels" do
    answer = "Según el diagrama de conexionado, la serie SCI (SERIE OBSTACULO) está asociada a estos " \
      "conectores: CN-112.SC y CN-109.CC. El conector CN-112 presenta los pines SC, PCP y NIV, " \
      "mientras que CN-109 dispone de los pines C1, C2, PC3, PC4, PC5, PC6 y PC7."
    evidence = [ { content: <<~TEXT } ]
      | SCI | SERIE OBSTACULO (CN-112.SC y CN-109.CC) |
      CN-112 — conector placa MR08; pines visibles: SC, PCP, NIV
      CN-109 — conector placa MR08; pines visibles: C1, C2, PC3, PC4, PC5, PC6, PC7
    TEXT

    assert_equal answer, processor.call(answer, evidence: evidence)
  end

  # Fase 6a: a claim between two digit-less printed labels is invisible to
  # IDENTIFIER_PATTERN, so until now the connection guard never even ran on it
  # and a chain assembled from two real traced edges (A -> X plus B -> X,
  # therefore A -> B) reached the technician as documented fact.
  test "rejects a wired pair chained from two traced edges that share an endpoint" do
    rendered = processor.call(
      "El LIMITADOR se conecta al PARACAIDAS.",
      evidence: [ { content: TRACED_EDGES } ]
    )

    assert_not_includes rendered, "LIMITADOR se conecta al PARACAIDAS"
    assert_includes rendered, t("unsupported_connection")
  end

  test "rejects the same chain written with an arrow" do
    rendered = processor.call("LIMITADOR -> PARACAIDAS", evidence: [ { content: TRACED_EDGES } ])

    assert_includes rendered, t("unsupported_connection")
  end

  test "preserves a wired pair named by a single traced action line" do
    answer = "LIMITADOR -> CONECTOR AI"

    assert_equal answer, processor.call(answer, evidence: [ { content: TRACED_EDGES } ])
  end

  test "preserves a traced pair restated in prose, keeping its citation marker" do
    answer = "El LIMITADOR se conecta al CONECTOR AI[1]."

    assert_equal answer, processor.call(answer, evidence: [ { content: TRACED_EDGES } ])
  end

  # The real control: both labels are in the evidence, but never as a pair on
  # one action line.
  test "rejects a wired pair whose labels only appear on separate evidence lines" do
    rendered = processor.call(
      "El LIMITADOR se conecta al CONECTOR AG.",
      evidence: [ { content: "LIMITADOR\nCONECTOR AG\nSERIE SEGURIDADES HUECO" } ]
    )

    assert_includes rendered, t("unsupported_connection")
  end

  test "rejects a traced pair reported inverted" do
    rendered = processor.call("CONECTOR AI -> LIMITADOR", evidence: [ { content: TRACED_EDGES } ])

    assert_includes rendered, t("unsupported_connection")
  end

  test "rejects a line that mixes one traced pair with one invented pair" do
    rendered = processor.call(
      "LIMITADOR -> CONECTOR AI, y PARACAIDAS -> CONECTOR AG.",
      evidence: [ { content: TRACED_EDGES } ]
    )

    assert_includes rendered, t("unsupported_connection")
  end

  # Fase 6b: a RECORD_TYPE: TOPOLOGY_EDGE traced by vision is a weaker source
  # than a leader-line trace, so the generation contract requires the answer
  # to state it was read from the image and must be confirmed against the
  # complete diagram. Without that qualifier the claim is indistinguishable
  # from an unverified vision read reported as settled fact.
  test "preserves a vision-derived pair when the answer states the image confirmation qualifier" do
    answer = "La imagen muestra que FOTOCELULA -> CONECTOR AG; debe confirmarse en el diagrama completo."

    assert_equal answer, processor.call(answer, evidence: [ { content: VISION_EDGE } ])
  end

  test "preserves a vision-derived pair restated in prose with the confirmation qualifier" do
    answer = "Según la imagen, la FOTOCELULA se conecta al CONECTOR AG; debe verificarse contra el esquema completo."

    assert_equal answer, processor.call(answer, evidence: [ { content: VISION_EDGE } ])
  end

  test "rejects a vision-derived pair when the answer omits the image confirmation qualifier" do
    rendered = processor.call("FOTOCELULA -> CONECTOR AG", evidence: [ { content: VISION_EDGE } ])

    assert_includes rendered, t("unsupported_connection")
  end

  test "rejects a vision-derived pair when the answer names the image but not the diagram confirmation" do
    rendered = processor.call(
      "La imagen muestra FOTOCELULA -> CONECTOR AG.",
      evidence: [ { content: VISION_EDGE } ]
    )

    assert_includes rendered, t("unsupported_connection")
  end

  test "leaves a connection sentence alone when no endpoint pair can be read from it" do
    answer = "El esquema no indica a que borne se conecta la fotocelula."

    assert_equal answer, processor.call(answer, evidence: [ { content: TRACED_EDGES } ])
  end

  # "conector" is a noun: naming one is not a claim about what it is wired to.
  test "does not treat naming a connector as a wired pair claim" do
    answer = "El CONECTOR AI aparece rotulado en el CONTROL LEVEL 1B."

    assert_equal answer, processor.call(answer, evidence: [ { content: TRACED_EDGES } ])
  end

  private

  # Rendering of two TOPOLOGY_EDGE records sharing the CONECTOR AI endpoint,
  # in the FIELD_RECORD grammar the ingestion writes.
  TRACED_EDGES = <<~TEXT
    FIELD_RECORD:
    RECORD_ID: FR-0000000000000001
    RECORD_TYPE: TOPOLOGY_EDGE
    ACTION: LIMITADOR -> CONECTOR AI
    EXPECTED_RESULT: DATA_NOT_AVAILABLE
    DERIVATION: leader_line
    EVIDENCE: LIMITADOR | CONECTOR AI
    END_FIELD_RECORD
    FIELD_RECORD:
    RECORD_ID: FR-0000000000000002
    RECORD_TYPE: TOPOLOGY_EDGE
    ACTION: PARACAIDAS -> CONECTOR AI
    EXPECTED_RESULT: DATA_NOT_AVAILABLE
    DERIVATION: leader_line
    EVIDENCE: PARACAIDAS | CONECTOR AI
    END_FIELD_RECORD
  TEXT

  # Same FIELD_RECORD grammar, but DERIVATION: vision — the Fase 6b case.
  VISION_EDGE = <<~TEXT
    FIELD_RECORD:
    RECORD_ID: FR-0000000000000003
    RECORD_TYPE: TOPOLOGY_EDGE
    ACTION: FOTOCELULA -> CONECTOR AG
    EXPECTED_RESULT: DATA_NOT_AVAILABLE
    DERIVATION: vision
    EVIDENCE: FOTOCELULA | CONECTOR AG
    END_FIELD_RECORD
  TEXT

  test "companion guidance drops an invented terminal value and code and keeps the diagnosis" do
    answer = <<~TEXT
      Para acotar la nivelación quiero separar si queda pasada o corta.
      El terminal X19 va a 24 V y el código E18 indica encoder.
    TEXT

    rendered = processor.call(answer, evidence: [], companion_guidance: true)

    assert_includes rendered, "pasada o corta"
    assert_not_includes rendered, "X19"
    assert_not_includes rendered, "24 V"
    assert_not_includes rendered, "E18"
    assert_not_equal t("uncited_technical_answer"), rendered
    assert_not_includes rendered, "DATA_NOT_AVAILABLE"
  end

  test "companion guidance keeps a visual identifier that is in the accepted observation" do
    answer = "En la foto se ve X17.\nPara acotar, ¿queda pasada o corta de nivel?"
    evidence = [ { content: "Orona\nPBCM-V3\nX17" } ]

    rendered = processor.call(answer, evidence: evidence, companion_guidance: true)

    assert_equal answer, rendered
  end

  test "companion guidance keeps a visible fault code named as an observation" do
    answer = "En la foto aparece E18."

    rendered = processor.call(answer, evidence: [ { content: "E18" } ], companion_guidance: true)

    assert_equal answer, rendered
  end

  test "companion guidance drops the invented meaning of a visible fault code" do
    answer = "E18 significa fallo de encoder."

    rendered = processor.call(answer, evidence: [ { content: "E18" } ], companion_guidance: true)

    assert_not_includes rendered, "significa"
    assert_not_includes rendered, "encoder"
  end

  test "companion guidance keeps a visible terminal named as an observation" do
    answer = "En la foto se ve X17."

    rendered = processor.call(answer, evidence: [ { content: "X17" } ], companion_guidance: true)

    assert_equal answer, rendered
  end

  test "companion guidance drops the invented function of a visible terminal" do
    evidence = [ { content: "X17" } ]
    [
      "X17 es la entrada de nivelación.",
      "X17 corresponde al sensor de nivel.",
      "El terminal X17 controla la nivelación.",
      "X17 sirve para la parada."
    ].each do |answer|
      rendered = processor.call(answer, evidence: evidence, companion_guidance: true)

      assert_not_includes rendered, "nivelación"
      assert_not_includes rendered, "sensor"
      assert_not_includes rendered, "parada"
    end
  end

  test "companion guidance keeps a question about a visible terminal changing" do
    evidence = [ { content: "X17" } ]
    [
      "En la foto se ve X17. ¿Cambia su estado cuando ocurre la falla?",
      "¿X17 cambia de estado cuando ocurre la falla?",
      "Observa X17 y dime si cambia."
    ].each do |answer|
      rendered = processor.call(answer, evidence: evidence, companion_guidance: true)

      assert_equal answer, rendered
    end
  end

  test "companion guidance keeps the diagnosis when a visible terminal function is removed" do
    answer = <<~TEXT
      Quiero separar si queda pasada o corta.
      X17 es la entrada de nivelación.
      ¿Qué hace la cabina al llegar?
    TEXT

    rendered = processor.call(answer, evidence: [ { content: "X17" } ], companion_guidance: true)

    assert_includes rendered, "pasada o corta"
    assert_includes rendered, "Qué hace la cabina"
    assert_not_includes rendered, "entrada de nivelación"
  end

  test "a documented terminal function stays on the normal safety path" do
    answer = "X17 es la entrada de nivelación."
    evidence = [ { content: "X17 es la entrada de nivelación." } ]

    rendered = processor.call(answer, evidence: evidence)

    assert_equal answer, rendered
  end

  test "companion guidance does not turn a plain diagnostic answer into an uncited refusal" do
    answer = "Quiero separar si la hoja intenta moverse.\n¿La hoja se mueve cuando llamas?"

    rendered = processor.call(answer, evidence: [], require_cited_evidence: true, companion_guidance: true)

    assert_equal answer, rendered
  end

  def processor
    @processor ||= Rag::AnswerSafetyProcessor.new(locale: :es)
  end
end
