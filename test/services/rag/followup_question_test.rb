# frozen_string_literal: true

require "test_helper"

class Rag::FollowupQuestionTest < ActiveSupport::TestCase
  SCHEMATIC = "RA-53 / P28 = +110 Vcc Ponto para ligar sinal do contato de engate do trinco, " \
              "confirmando portas de pavimento fechada. RA-94/ A- = 0 VOLT"
  # A terminal table: each terminal and its function, no instruction.
  SUPPLY = "| RA-94/ A- = 0 VOLT | Ponto para ligar referencia das tensões de alimentação. |\n" \
           "| RA-30/ A4+ = 110 Vcc | Ponto para ligar alimentação do circuito de trinco e palhetas das portas de pavimento. |"
  # A passage that directs the measurement.
  DIRECTED = "Com a porta fechada e trabada, medir a tensão em RA-53/P28 em relação a RA-94/A-: deve indicar +110 Vcc."
  SOURCES = [
    { "index" => 1, "number" => 1, "content" => SCHEMATIC, "document" => "esquema.pdf", "applicability" => "compatible" },
    { "index" => 2, "number" => 2, "content" => "Quando falha de P28 - porta aberta - revisar linha dos trincos",
      "document" => "manual.pdf", "applicability" => "reference_only", "reference_only" => true },
    { "index" => 3, "number" => 3, "content" => DIRECTED, "document" => "manual.pdf", "applicability" => "compatible" },
    { "index" => 4, "number" => 4, "content" => SUPPLY, "document" => "manual.pdf", "applicability" => "compatible" },
    { "index" => 5, "number" => 5, "content" => "Quando falha de P28 - porta aberta - revisar linha dos trincos",
      "document" => "manual.pdf", "applicability" => "compatible" }
  ].freeze
  READING = "Con la puerta cerrada y trabada medí 0 Vcc en RA-53/P28 respecto de RA-94/A-"

  def decide(raw, texts: [ READING ], outcome: nil, episode: nil, sources: SOURCES, unconfirmed_reference: false)
    field = Rag::FollowupQuestion.extract(raw)
    Rag::FollowupQuestion.decide(field, sources: sources, technician_texts: texts, outcome: outcome, episode: episode,
      unconfirmed_reference: unconfirmed_reference)
  end

  test "the generator is asked for the field only with FIELD_CHECK_OUTCOME on" do
    with_check_outcome_flag("true") do
      assert_includes Rag::CompanionDirectAnswer.system_prompt, Rag::CompanionDirectAnswer::FOLLOWUP_CONTRACT
      contextual = Rag::CompanionDirectAnswer.system_prompt(contextual: true)
      assert_includes contextual, Rag::CompanionDirectAnswer::DIAGNOSTIC_FOLLOWUP.strip
      assert_not_includes contextual, Rag::CompanionDirectAnswer::LEGACY_FOLLOWUP_RULES
    end
    with_check_outcome_flag("false") do
      assert_equal Rag::CompanionDirectAnswer::SYSTEM_PROMPT, Rag::CompanionDirectAnswer.system_prompt
    end
  end

  test "no field leaves the prose path untouched" do
    assert_nil Rag::FollowupQuestion.extract("Revisa el trinco [1]. ¿Engancha?")
  end

  test "the field is split from the prose and prose questions are dropped" do
    field = Rag::FollowupQuestion.extract(
      "Su lectura de 0 Vcc difiere de los +110 Vcc del esquema [1]. ¿Midió bien?\n\n" \
      "<seguimiento origen=\"terreno\">¿El contacto de enganche cierra cuando la puerta queda trabada?</seguimiento>"
    )

    assert_equal "Su lectura de 0 Vcc difiere de los +110 Vcc del esquema [1].", field.body
    assert_equal "terreno", field.origin
    assert_equal "¿El contacto de enganche cierra cuando la puerta queda trabada?", field.question
    assert_equal [ "¿Midió bien?" ], field.dropped_body_questions
  end

  test "an unclosed tag never reaches the technician" do
    field = Rag::FollowupQuestion.extract("Texto [1].\n<seguimiento origen=\"terreno\">¿El trinco engancha?")

    assert_equal "Texto [1].", field.body
    assert_equal "¿El trinco engancha?", field.question
  end

  test "a field clarification is valid without a citation" do
    decision = decide("<seguimiento origen=\"terreno\">¿Qué observó en el contacto de enganche al trabar la puerta?</seguimiento>")

    assert decision.valid?, decision.reason
    assert_equal "¿Qué observó en el contacto de enganche al trabar la puerta?", Rag::FollowupQuestion.line(decision)
  end

  test "a field clarification may name the terminals the technician gave" do
    decision = decide("<seguimiento origen=\"terreno\">¿La lectura en RA-53/P28 cambia al mover el trinco?</seguimiento>")

    assert decision.valid?, decision.reason
  end

  test "a field clarification may not speak for the manual" do
    decision = decide("<seguimiento origen=\"terreno\">¿Según el manual el contacto debe dar continuidad?</seguimiento>")

    assert_equal "attributed_without_source", decision.reason
  end

  test "a field clarification may not bring a documented value without its source" do
    decision = decide("<seguimiento origen=\"terreno\">¿Llega a medir +110 Vcc con la puerta trabada?</seguimiento>")

    assert_equal "documented_value_without_source", decision.reason
  end

  test "a field clarification may not invent a terminal" do
    decision = decide("<seguimiento origen=\"terreno\">¿Qué mide en el borne X17?</seguimiento>")

    assert_equal "term_not_in_case", decision.reason
  end

  test "a manual check backed by the cited source is valid and carries its citation" do
    decision = decide("<seguimiento origen=\"manual\" fuente=\"3\">¿Con la puerta trabada mide +110 Vcc en P28?</seguimiento>")

    assert decision.valid?, decision.reason
    assert_equal "¿Con la puerta trabada mide +110 Vcc en P28? [3]", Rag::FollowupQuestion.line(decision)
  end

  test "a terminal table names the terminals and their function; it does not back a measurement between them" do
    [
      "Con la puerta cerrada y trabada, ¿qué tensión mide entre RA-30/A4+ y RA-94/A-?",
      "¿Cuánto marca el voltímetro entre RA-30/A4+ y RA-94/A-?",
      "¿Hay 110 Vcc entre RA-30/A4+ y RA-94/A-?",
      "¿Qué lectura obtiene en RA-30/A4+ respecto de A-?"
    ].each do |question|
      decision = decide("<seguimiento origen=\"manual\" fuente=\"4\">#{question}</seguimiento>")

      assert_equal "action_not_in_source", decision.reason, question
    end
  end

  test "the same terminals asked as a measurement without a citation are a manual check without its source" do
    decision = decide("<seguimiento origen=\"terreno\">¿Qué tensión hay entre RA-30/A4+ y RA-94/A-?</seguimiento>")

    assert_equal "manual_check_without_source", decision.reason
  end

  test "a field question may name a documented terminal to locate a part" do
    decision = decide(
      "<seguimiento origen=\"terreno\">¿El cable que va al contacto de engate del trinco (P28) está conectado y firme en la placa?</seguimiento>",
      texts: [ "Alineé el trinco y ahora la puerta cierra y engancha, pero el display sigue marcando EA" ]
    )

    assert decision.valid?, decision.reason
  end

  test "on an unconfirmed reference no measurement, connection or adjustment is asked, in any wording or origin" do
    [
      [ "manual\" fuente=\"3", "¿Con la puerta trabada mide +110 Vcc en P28?" ],
      [ "manual\" fuente=\"4", "Con la puerta cerrada y trabada, ¿qué tensión mide entre RA-30/A4+ y RA-94/A-?" ],
      [ "terreno", "¿Cuánto marca el multímetro en el contacto de enganche?" ],
      [ "terreno", "¿Puede puentear el contacto de enganche y probar la maniobra?" ],
      [ "terreno", "¿Ajusta el contacto de enganche hasta que cierre?" ]
    ].each do |origin, question|
      decision = decide("<seguimiento origen=\"#{origin}\">#{question}</seguimiento>", unconfirmed_reference: true)

      assert_equal "operation_on_unconfirmed_reference", decision.reason, question
    end
  end

  test "on an unconfirmed reference what the technician observed is still asked, with or without a citation" do
    [
      "<seguimiento origen=\"terreno\">¿El contacto de enganche del trinco cierra eléctricamente con la puerta cerrada y trabada?</seguimiento>",
      "<seguimiento origen=\"terreno\">¿Qué observó en el contacto de engate cuando la puerta queda trabada?</seguimiento>",
      "<seguimiento origen=\"terreno\">¿La lectura de 0 Vcc en RA-53/P28 la tomó con la puerta trabada?</seguimiento>",
      "<seguimiento origen=\"manual\" fuente=\"5\">¿La falla de P28 aparece con la puerta de piso abierta?</seguimiento>",
      "<seguimiento origen=\"manual\" fuente=\"1\">¿El display marca EA mientras P28 está en 0 Vcc?</seguimiento>"
    ].each do |raw|
      decision = decide(raw, unconfirmed_reference: true)

      assert decision.valid?, "#{raw}: #{decision.reason}"
    end
  end

  test "another equipment: a measurement its source directs is valid, the same one on a pin table is not" do
    sources = [
      { "number" => 1, "content" => "Conector J5: J5-1 alimentación 24 Vcc del operador, J5-3 común.", "applicability" => "compatible" },
      { "number" => 2, "content" => "Con la puerta cerrada, comprobar la tensión entre J5-1 y J5-3; debe ser 24 Vcc.", "applicability" => "compatible" }
    ]
    texts = [ "La puerta del piso 3 no cierra y el operador no responde" ]
    question = "¿Hay 24 Vcc entre J5-1 y J5-3 con la puerta cerrada?"

    backed = decide("<seguimiento origen=\"manual\" fuente=\"2\">#{question}</seguimiento>", texts: texts, sources: sources)
    table = decide("<seguimiento origen=\"manual\" fuente=\"1\">#{question}</seguimiento>", texts: texts, sources: sources)

    assert backed.valid?, backed.reason
    assert_equal "action_not_in_source", table.reason
  end

  test "a citation makes the question a manual one" do
    decision = decide("<seguimiento origen=\"terreno\">¿Con la puerta trabada mide +110 Vcc en P28? [3]</seguimiento>")

    assert decision.valid?, decision.reason
    assert_equal "manual", decision.origin
  end

  test "a manual check needs a source" do
    decision = decide("<seguimiento origen=\"manual\">¿Mide +110 Vcc en P28?</seguimiento>")

    assert_equal "manual_without_source", decision.reason
  end

  test "a manual check cannot cite a reference only source" do
    decision = decide("<seguimiento origen=\"manual\" fuente=\"2\">¿Revisó la línea de trincos?</seguimiento>")

    assert_equal "source_not_citable", decision.reason
  end

  test "a manual check cannot carry a value its source does not hold" do
    decision = decide("<seguimiento origen=\"manual\" fuente=\"1\">¿Mide 24 Vcc en P28?</seguimiento>")

    assert_equal "term_not_in_source", decision.reason
  end

  test "only one question per field" do
    decision = decide("<seguimiento origen=\"terreno\">¿El trinco engancha? ¿Y la puerta cierra?</seguimiento>")

    assert_equal "not_one_question", decision.reason
  end

  test "a question about only what this turn reported is dropped" do
    decision = decide(
      "<seguimiento origen=\"terreno\">¿La puerta cierra y engancha?</seguimiento>",
      texts: [ "Alineé el trinco y ahora la puerta cierra y engancha, pero el display sigue marcando EA" ]
    )

    assert_equal "already_answered", decision.reason
  end

  test "a partial answer leaves the other half askable" do
    decision = decide(
      "<seguimiento origen=\"terreno\">¿El display sigue marcando EA con la puerta trabada?</seguimiento>",
      texts: [ "Alineé el trinco y la puerta cierra y engancha" ]
    )

    assert decision.valid?, decision.reason
  end

  test "a settled check asked in other words is dropped" do
    settled = Rag::CheckOutcome::Part.new(
      question_id: "q1", part_id: "p1", text: "¿El trinco engancha al cerrar la puerta?", state_before: nil,
      state: "complete", settled_this_turn: true, quote: "engancha", reply_id: "r1"
    )
    outcome = Struct.new(:active, :closed).new([ settled ], [])
    decision = decide(
      "<seguimiento origen=\"terreno\">¿Al cerrar la puerta, engancha el trinco?</seguimiento>",
      texts: [ "La lectura sigue en 0 Vcc" ], outcome: outcome
    )

    assert_equal "already_answered", decision.reason
  end

  test "the pending is the published line" do
    decision = decide("<seguimiento origen=\"manual\" fuente=\"3\">¿Con la puerta trabada mide +110 Vcc en P28?</seguimiento>")
    text = Rag::FollowupQuestion.publish("Su lectura de 0 Vcc difiere del esquema [1].", decision)
    pending = Rag::FollowupQuestion.pending(text, decision, sources: SOURCES, locale: :es)

    assert_includes text, pending["question"]
    assert_equal "¿Con la puerta trabada mide +110 Vcc en P28?", pending["question"]
  end

  test "a dropped field publishes nothing and stores nothing" do
    decision = decide("<seguimiento origen=\"terreno\">¿Qué mide en el borne X17?</seguimiento>")
    text = Rag::FollowupQuestion.publish("Cuerpo.", decision)

    assert_equal "Cuerpo.", text
    assert_nil Rag::FollowupQuestion.pending(text, decision, sources: SOURCES, locale: :es)
  end
end
