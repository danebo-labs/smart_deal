# frozen_string_literal: true

require "test_helper"

class Rag::Case49TraceReplayTest < ActiveSupport::TestCase
  TURNS = JSON.parse(Rails.root.join("test/fixtures/files/field_companion/otis_case49_20261202.json").read).fetch("turns")
  LED_UNOBSERVED = "No observé el LED 3 de down."

  test "the captured budget edge preserves the unobserved LED and publishes a coherent closure" do
    turn = TURNS.fetch("275")
    cid = turn.fetch("correlation_id")
    now = Time.iso8601(turn.fetch("episode_before").fetch("updated_at"))
    travel_to now do
      episode, perception = reduce(turn, now)
      assert_operator JSON.generate(episode.serial_hash.compact).bytesize, :>, Rag::ActiveEpisode.max_bytes
      payload = episode.to_h
      assert_operator JSON.generate(payload).bytesize, :<=, Rag::ActiveEpisode.max_bytes
      reloaded = Rag::ActiveEpisode.parse(payload, now: now)
      assert_equal "complete", Rag::AnswerContract.part_state(reloaded, "p3")
      assert reloaded.checks.any? { |item| item.values_at("subject", "status", "correlation_id") == [ LED_UNOBSERVED, "not_done", cid ] }

      context = FieldCases::TurnContext.new(active_episode: payload, conversation_history: history)
      context.send(:remember_diagnostic_turn, cid, perception.diagnosis)
      result = publish(turn, reloaded, context)

      assert result.dig(:companion_publication, "accepted"), result.fetch(:companion_publication).inspect
      assert_equal :close, result.fetch(:next_step).action
      assert_not_includes result.fetch(:answer), "hoy A llega a P7.5"
      assert_not_includes result.fetch(:answer), "no apareció ninguno de los dos viajes"
      assert_includes result.fetch(:answer), "el SDI se mantuvo estable."
      assert_includes result.fetch(:answer), "no apareció S03 nuevo"
      assert_includes result.fetch(:answer), "restituyó A a P7.4 y B a P7.5"
      assert_nil Rag::ActiveEpisodeTurn.apply_next_step!(reloaded, result.fetch(:next_step), cid)
      assert_nil reloaded.pending_question
      context.active_episode = reloaded.to_h
      assert_includes context.active_episode.fetch("checks").pluck("subject"), LED_UNOBSERVED

      speech = FieldCases::SpokenAnswer.call(result.fetch(:answer), session: context, correlation_id: cid, locale: :es)
      assert_includes speech, "Restituyó A a P7.4 y B a P7.5"
      assert_includes speech, "el SDI se mantuvo estable."
      assert_includes speech, "no apareció S03 nuevo"
      assert_not_includes speech, "hoy A llega"
      assert_not_includes speech, "ninguno de los dos viajes"
      assert_equal 1, speech.scan(/LED 3 Down/i).length
    end
  end

  test "speech preserves the safety precondition and leaves out the old unverified identification" do
    turn = TURNS.fetch("273")
    now = Time.iso8601(turn.dig("checkpoint", "updated_at"))
    travel_to now do
      context = FieldCases::TurnContext.new(active_episode: turn.fetch("checkpoint"), conversation_history: history)
      speech = FieldCases::SpokenAnswer.call(turn.fetch("published"), session: context,
        correlation_id: turn.fetch("correlation_id"), locale: :es)

      assert speech.start_with?("Antes de tocar los conectores, desenergice el equipo según el procedimiento de seguridad de su empresa.")
      assert_includes speech, "dejar SDI-DIR en 0"
      assert_includes speech, "se registró un S03 nuevo"
      assert_not_includes speech, "Todavía no he seguido cada canal hasta su borne"
    end
  end

  test "the republished question speaks both results without the old unverified identification" do
    turn = TURNS.fetch("274")
    now = Time.iso8601(turn.dig("checkpoint", "updated_at"))
    travel_to now do
      context = FieldCases::TurnContext.new(active_episode: turn.fetch("checkpoint"), conversation_history: history)
      question = turn.dig("checkpoint", "pending_question", "question")
      speech = FieldCases::SpokenAnswer.call(turn.fetch("published"), session: context,
        correlation_id: turn.fetch("correlation_id"), locale: :es, repeated_question: question)

      assert_includes speech, question
      assert_not_includes speech, "Todavía no he seguido cada canal hasta su borne"
    end
  end

  test "result cleanup preserves supported present findings and a valid absence of new codes" do
    text = "- **Hallazgo:** Hoy B2 está cerrado. Según el registro, estaba abierto.\n" \
      "- **Resultado:** El final de carrera quedó estable y no apareció ninguno de los códigos.\n"
    assert_equal text, Rag::DiagnosticClosureText.call(text, turn: "Hoy B2 está cerrado.")
    assert_equal "El final de carrera quedó estable.",
      Rag::DiagnosticClosureText.symptom_fragment("El final de carrera quedó estable y no apareció ninguno de los ciclos.")
  end

  private

  def reduce(turn, now)
    episode = Rag::ActiveEpisode.parse(turn.fetch("episode_before"), now: now)
    text = turn.fetch("message")
    indexed = Rag::NumberedPerception.new(turn.fetch("interpreter_raw"), spans: Rag::TurnSpans.new(text),
      episode: episode, turn: text, explicit_case: true)
    assert_empty indexed.errors
    perception = Rag::TurnPerception.build(indexed.payload, turn: text, episode: episode,
      catalog: nil, viewer_account: nil, indexed: indexed)
    decision = Rag::RoutePolicy.call(previous: episode, perception: perception, focus_count: 2, turn: text)
    Rag::WorkContextReducer.apply!(episode: episode, perception: perception, decision: decision,
      turn: text, correlation_id: turn.fetch("correlation_id"), now: now)
    [ episode, perception ]
  end

  def publish(turn, episode, context)
    service = BedrockRagService.allocate
    service.instance_variable_set(:@companion_direct_turn, true)
    service.instance_variable_set(:@citation_processor, Bedrock::CitationProcessor.new)
    source = turn.fetch("source")
    chunks = Array.new(5) { |index| { case_number: index + 1, case_gap: true } }
    chunks << { case_number: source.fetch("number"), content: source.fetch("row"),
                bedrock_source_uri: source.fetch("uri"), metadata: source.fetch("metadata") }
    service.send(:finish_companion_turn_generation, question: turn.fetch("message"), raw_answer: turn.fetch("draft"),
      chunks: chunks, response_locale: :es, retrieval: {}, stop_reason: "end_turn", episode: episode,
      technician_texts: TURNS.values.pluck("message"), manufacturer: "Otis",
      correlation_id: turn.fetch("correlation_id"), conv_session: context)
  end

  def history
    TURNS.values.flat_map do |turn|
      [ { "role" => "user", "content" => turn.fetch("message"), "correlation_id" => turn.fetch("correlation_id") },
        { "role" => "assistant", "content" => turn.fetch("published"), "correlation_id" => turn.fetch("correlation_id") } ]
    end
  end
end
