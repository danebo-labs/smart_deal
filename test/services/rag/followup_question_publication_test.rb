# frozen_string_literal: true

require "test_helper"

# The decided follow-up is the question the turn publishes and the pending it
# stores, through the whole direct reference path. Synthetic sources, no brand.
class Rag::FollowupQuestionPublicationTest < ActiveSupport::TestCase
  PIN = "s3://kb/manuals/controller-a.pdf"
  SCHEMATIC = "RA-53 / P28 = +110 Vcc Ponto para ligar sinal do contato de engate do trinco, " \
              "confirmando portas de pavimento fechada. RA-94/ A- = 0 VOLT"
  TURN = "Con la puerta cerrada y trabada medí 0 Vcc en RA-53/P28 respecto de RA-94/A-. Te adjunto la foto del esquema"
  PLATE = { "type" => "controller", "question" => "¿Qué rótulo tiene la placa del controlador?", "targets" => [] }.freeze
  BODY = "Su lectura de 0 Vcc en RA-53/P28 con la puerta cerrada y trabada no coincide con lo documentado: «RA-53 / P28 = +110 Vcc» [1]."
  QUESTION = "¿Qué observó en el contacto de enganche del trinco con la puerta trabada?"

  DIRECTED = "#{SCHEMATIC}\nCom a porta fechada e trabada, medir a tensão em RA-53/P28 em relação a RA-94/A-: deve indicar +110 Vcc."

  def finish(raw, reference_mode: true, content: SCHEMATIC)
    service = BedrockRagService.allocate
    service.instance_variable_set(:@companion_direct_turn, true)
    service.instance_variable_set(:@citation_processor, Bedrock::CitationProcessor.new)
    chunks = [ { case_number: 1, content: content, location_uri: PIN, metadata: { "page_number" => 9, "original_source_uri" => PIN, "canonical_name" => "Controller A" } } ]
    service.send(:finish_companion_turn_generation, question: TURN, raw_answer: raw,
      chunks: chunks, response_locale: :es, retrieval: {}, stop_reason: "end_turn",
      technician_texts: [ TURN ], manufacturer: nil, reference_pending: PLATE.dup,
      reference_mode: reference_mode, correlation_id: "query:t4")
  end

  test "a field clarification is published once and stored as the pending" do
    with_check_outcome_flag("true") do
      result = finish("#{BODY} ¿Midió bien?\n\n<seguimiento origen=\"terreno\">#{QUESTION}</seguimiento>")

      assert_equal :answered, result[:route_outcome], result[:answer]
      assert_equal QUESTION, result.dig(:pending_question, "question")
      assert_equal 1, result[:answer].scan(QUESTION).size
      assert_equal 1, result[:answer].count("¿")
      assert_not_includes result[:answer], "seguimiento"
      assert_not_includes result[:answer], PLATE["question"]
    end
  end

  test "a manual check publishes its citation and stores the cited source as target" do
    question = "¿El display marca EA mientras P28 está en 0 Vcc?"
    with_check_outcome_flag("true") do
      result = finish("#{BODY}\n\n<seguimiento origen=\"manual\" fuente=\"1\">#{question}</seguimiento>")

      assert_includes result[:answer], "#{question} [1]"
      assert_equal question, result.dig(:pending_question, "question")
      assert result.dig(:pending_question, "targets").any?
    end
  end

  test "a measurement its source directs is published outside the reference route and dropped inside it" do
    question = "¿Con la puerta trabada mide +110 Vcc en P28?"
    raw = "#{BODY}\n\n<seguimiento origen=\"manual\" fuente=\"1\">#{question}</seguimiento>"
    with_check_outcome_flag("true") do
      direct = finish(raw, reference_mode: false, content: DIRECTED)
      reference = finish(raw, content: DIRECTED)

      assert_includes direct[:answer], "#{question} [1]"
      assert_equal question, direct.dig(:pending_question, "question")
      assert_not_includes reference[:answer], "?"
      assert_nil reference[:pending_question]
    end
  end

  test "a measurement between terminals of a function table is dropped even outside the reference route" do
    question = "¿Con la puerta trabada mide +110 Vcc en P28?"
    with_check_outcome_flag("true") do
      result = finish("#{BODY}\n\n<seguimiento origen=\"manual\" fuente=\"1\">#{question}</seguimiento>", reference_mode: false)

      assert_not_includes result[:answer], question
      assert_nil result[:pending_question]
    end
  end

  test "a dropped field leaves the turn without a question, a pending or the plate question" do
    with_check_outcome_flag("true") do
      result = finish("#{BODY}\n\n<seguimiento origen=\"terreno\">¿Qué mide en el borne X17?</seguimiento>")

      assert_equal :answered, result[:route_outcome], result[:answer]
      assert_nil result[:pending_question]
      assert_not_includes result[:answer], "?"
    end
  end

  test "the field also decides outside the reference mode" do
    with_check_outcome_flag("true") do
      result = finish("#{BODY}\n\n<seguimiento origen=\"terreno\">#{QUESTION}</seguimiento>", reference_mode: false)

      assert_equal QUESTION, result.dig(:pending_question, "question")
      assert result[:answer].end_with?(QUESTION), result[:answer]
    end
  end

  test "a draft without the field keeps the prose path" do
    with_check_outcome_flag("true") do
      result = finish("#{BODY}\n\n#{QUESTION}")

      assert_includes result[:answer], QUESTION
      assert_equal QUESTION, result.dig(:pending_question, "question")
    end
  end
end
