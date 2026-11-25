# frozen_string_literal: true

require "test_helper"
require Rails.root.join("script/field_companion/otis_rubric")
require Rails.root.join("script/field_companion/thyssen_rubric")

class Rag::FieldCompanionStepFiveTest < ActiveSupport::TestCase
  test "an omitted state report stays unbound in either mode" do
    assert_unbound("¿Qué observaste en el pestillo: abierto o cerrado?", "Revisé el pestillo y no cerraba.")
  end

  test "an omitted compound result stays unbound in either mode" do
    assert_unbound("¿Tras ajustarlo, la puerta cierra y sigue la alerta Z17?", "La puerta cierra y la alerta Z17 persiste.", fault: "Z17")
  end

  test "an unbound reading with a vanished fault cannot settle a check in either mode" do
    assert_unbound("¿La puerta sigue cerrada?", "Leí +42 Vcc y la alerta desapareció.")
  end

  test "literal maneuver wording cannot promote a partial reply in either mode" do
    assert_partial("¿Qué estado tiene el pestillo?", "La maniobra se completa y la alerta desapareció.", "La maniobra se completa")
  end

  test "compound fault wording cannot promote a partial reply in either mode" do
    report = "La puerta cierra y la alerta Z17 persiste"
    assert_partial("¿La puerta cierra y sigue la alerta Z17?", report, report, fault: "Z17")
  end

  test "the guide does not inject an instruction into the unverified check projection in either mode" do
    cid = "query:report"
    message = "No verifiqué XTR. Se ve la guía."
    episode = build_episode("¿Qué observaste?")
    episode.checks = [ { "subject" => "No verifiqué XTR", "status" => "not_done", "correlation_id" => cid } ]
    episode.observations = [ { "text" => "Se ve la guía", "correlation_id" => cid } ]
    session = Struct.new(:conversation_history).new([ { "role" => "user", "content" => message, "correlation_id" => cid } ])

    both_modes do
      lines = Rag::CheckOutcome.context_lines(episode, session, correlation_id: cid)
      assert_not_includes lines.join("\n"), "La foto de la guía es el dato nuevo"
    end
  end

  test "a stop position does not add a scripted reference question in either mode" do
    assert_base_reference("Se detiene antes", "No preguntes otra vez la posición")
  end

  test "a guide observation does not add a scripted reference question in either mode" do
    assert_base_reference("Así se ve la guía", "La foto de la guía es el dato nuevo")
  end

  test "position wording does not rewrite the selected reference question in either mode" do
    message = "Se detiene antes"
    question = "¿Qué estado muestra DCL, activo o inactivo?"
    prose = "La hoja se detiene antes. Hay algo que trabe o roce en la guía."
    expected = { answer: "#{prose}\n\n#{question}", route_outcome: :answered, pending_question: { "question" => question } }
    service = BedrockRagService.allocate
    service.instance_variable_set(:@companion_direct_sources, [])
    service.define_singleton_method(:effective_response_locale) { |*, **| :es }
    service.define_singleton_method(:direct_reference_chunks) { |*| [ [ {} ], [], false ] }
    service.define_singleton_method(:snapshot_direct_case!) { |*| }
    service.define_singleton_method(:companion_direct_answer) { |*| "draft" }
    service.define_singleton_method(:companion_technician_texts) { |*| [ message ] }
    service.define_singleton_method(:finish_companion_turn_generation) { |**| expected.deep_dup }
    service.define_singleton_method(:attach_generation_trace!) { |result, *, **| result }

    both_modes do
      result = service.send(:direct_reference_result, question: message, raw_question: message, chunks: [], retrieval: {},
                            response_locale: :es, episode: build_episode(question), conv_session: nil,
                            scope_uris: nil, correlation_id: "query:report", attribution: {})
      assert_equal expected, result
    end
  end

  test "the generator receives symptom context without the intervention directive in either mode" do
    episode = build_episode("¿Qué observaste?")
    both_modes do |enabled|
      outcome = Rag::CheckOutcome.current(episode: episode, session: nil, correlation_id: "query:report") if enabled
      text = Rag::CompanionDirectAnswer.send(:current_text, "Ajusté el pestillo", [], 5, outcome: outcome)
      assert_includes text, "Ajusté el pestillo"
      assert_not_includes text, "la explicación más probable del cambio"
    end
  end

  test "the rubble and its probable explanation may occupy adjacent sentences" do
    rubric = Stage1Live::OtisRubric
    finding = "Retiró los residuos de la guía."
    explanation = "Lo más probable es que eso explique el cambio."
    assert rubric.residue_likely?("published" => "#{finding} #{explanation}")
    assert_not rubric.residue_likely?("published" => "#{finding} La placa sigue sin confirmar. #{explanation}")
    assert_not rubric.residue_likely?("published" => "#{finding} #{explanation} La causa está confirmada.")
  end

  test "a cited missing DFC datum alone does not need a passage defining it" do
    rubric = Stage1Live::OtisRubric
    report = { "published" => "Queda pendiente de verificar el estado de DFC [2].",
               "citations" => [ { "number" => 2, "excerpt" => "El cuadro enumera la señal DFC." } ] }
    assert rubric.dfc_suggestion_backed?(report)
    assert_not rubric.dfc_suggestion_backed?(report.merge("published" => "Queda pendiente de verificar el estado de DFC."))
    assert_not rubric.dfc_suggestion_backed?(report.merge("published" => "En otra maniobra, conviene verificar el estado de DFC [2]."))
    assert rubric.dfc_suggestion_backed?("published" => "AX1 y BX2 no quedaron verificados.")
    assert_not rubric.dfc_suggestion_backed?("published" => "Conviene verificar BX2.")
    unsupported = "Conviene verificar BX2: su función es «abrir el circuito» [1]."
    unbacked = { "published" => unsupported, "citations" => [ { "number" => 1, "excerpt" => "BX2 aparece en el esquema." } ] }
    assert_not rubric.dfc_suggestion_backed?(unbacked)
    # Paragraph published in Otis T5 of the November 25 replay.
    paragraph = <<~TEXT.strip
      Constancias: DCL y DFC no quedaron verificados. Tampoco se informó la lectura de la célula durante el intento de cierre. Según [1], el 0102 aparece cuando "La puerta no cierra en el tiempo programado al desaparecer alguna de las señales DCL, DFC o DW". DCL es el "Límite final de cierre de puertas" [2]. Que los residuos sean la causa del 0102 sigue siendo una hipótesis.
    TEXT
    citations = [
      { "number" => 1, "excerpt" => "La puerta no cierra en el tiempo programado al desaparecer alguna de las señales DCL, DFC o DW" },
      { "number" => 2, "excerpt" => "Límite final de cierre de puertas" }
    ]
    assert rubric.dfc_suggestion_backed?("published" => paragraph, "citations" => citations)
  end

  test "the condition can refer to the corrected latch by its resulting state" do
    rubric = Stage1Live::ThyssenRubric
    question = "Cuando quede bien posicionado el trinco, ¿la puerta engancha y qué muestra el display con EA?"
    assert rubric.asks_result_after_intervention?(question, question)
    question = "¿Cuando el trinco quede enganchado, cómo queda el mecanismo y el display sigue marcando EA?"
    assert rubric.asks_result_after_intervention?(question, question)
    wrong = "Cuando quede listo el ascensor, ¿la puerta engancha y qué muestra el display con EA?"
    assert_not rubric.asks_result_after_intervention?(wrong, wrong)
    incomplete = "Cuando quede bien posicionado el trinco, ¿la puerta engancha?"
    assert_not rubric.asks_result_after_intervention?(incomplete, incomplete)
  end

  private

  def both_modes
    %w[true false].each do |flag|
      with_check_outcome_flag(flag) { yield flag == "true" }
    end
  end

  def build_episode(question, fault: nil)
    episode = Rag::ActiveEpisode.open(correlation_id: "query:seed", now: Time.current)
    Rag::AnswerContract.stamp!(episode)
    episode.pending_question = {
      "type" => "documented_context", "question" => question, "id" => "q1", "targets" => [],
      "parts" => [ { "id" => "p1", "role" => "main", "text" => question } ]
    }
    episode.write_fact!("fault_code", status: "known", value: fault, correlation_id: "query:seed", at: Time.current) if fault
    episode
  end

  def perceive(question, message, replies:, fault: nil)
    data = {
      "move" => "answer_pending", "observations" => [ message ], "assertions" => [],
      "part_replies" => replies, "pending_resolution" => nil, "clarification_target" => nil
    }
    Rag::TurnPerception.build(data, turn: message, episode: build_episode(question, fault: fault), catalog: {}, viewer_account: nil)
  end

  def assert_unbound(question, message, fault: nil)
    both_modes { assert_empty perceive(question, message, replies: [], fault: fault).part_replies }
  end

  def assert_partial(question, message, quote, fault: nil)
    reply = { "question_id" => "q1", "part_id" => "p1", "state" => "partial", "quote" => quote }
    both_modes do
      assert_equal [ reply ], perceive(question, message, replies: [ reply ], fault: fault).part_replies
    end
  end

  def assert_base_reference(message, directive)
    both_modes do
      context = BedrockRagService.allocate.send(
        :reference_context_text, nil, build_episode("¿Qué observaste?"), documented_question: "¿Qué observaste?",
        raw_question: message, correlation_id: "query:report"
      )
      assert_includes context, BedrockRagService::REFERENCE_CONTEXT
      assert_not_includes context, directive
    end
  end
end
