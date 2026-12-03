# frozen_string_literal: true

require "test_helper"
require_relative "../../support/case_capture_replay"

class Rag::Case58TraceReplayTest < ActiveSupport::TestCase
  include CaseCaptureReplay

  TURNS = CaseCaptureReplay.load_capture("otis_case58_20261203.json").fetch("turns")

  class Interpreter
    attr_reader :requests

    def initialize(responses)
      @responses = responses
      @requests = []
    end

    def converse(params)
      @requests << JSON.parse(params.dig(:messages, 0, :content, 0, :text))
      raw = @responses.fetch(@requests.length - 1)
      block = { "tool_use" => { "name" => "turn_perception", "input" => raw } }
      message = Struct.new(:content).new([ block ])
      Struct.new(:output, :usage, :stop_reason).new(Struct.new(:message).new(message), {}, "tool_use")
    end
  end

  test "the captured unavailable reference advances to a current observation on the web and in speech" do
    result, = replay(3)
    assert_includes result.stored.observations.pluck("text"), "No tengo registro de cómo estaban conectados antes."
    assert_equal "deferred", Rag::AnswerContract.part_state(result.stored, "p1")
    assert_question("¿La placa SPBC3 o el cable del encoder tienen rotulado cuál conector es el canal A y cuál el B?", result)
    [ result.answer, result.spoken ].each do |text|
      assert_includes text, "La comprobación quedó registrada"
      assert_not_includes text, "registro del cableado original"
      assert_not_includes text, "No pude preparar una orientación fiable"
    end
  end

  test "the unmodified trial capture survives final validation and stays open without an old question" do
    result, perception, client = replay(4)

    assert_equal 2, client.requests.size
    assert perception.pending_reply_unbound
    assert_equal :answered, result.result[:route_outcome]
    assert_nil result.apply_error
    assert_nil result.stored.pending_question
    assert_equal "deferred", Rag::AnswerContract.part_state(result.stored, "p1")
    [ result.answer, result.spoken ].each do |text|
      assert_includes text, "dos viajes controlados"
      assert_includes text, "dejó de parpadear"
      assert_includes text, "estaba apagado"
      assert_includes text, "S03.9"
      assert_not_includes text, "¿"
      assert_not_includes text, "No pude preparar una orientación fiable"
    end
    tampered = result.result.fetch(:companion_publication).fetch("field_text") + " Cambia la configuración."
    assert_equal [ "field_text_changed" ], Rag::CompanionTurnPublication.after_guards(
      tampered, result.result.fetch(:companion_publication)).pluck("detail")
  end

  test "one independent trial clarification survives invalid prior replies and a short confirmation closes" do
    turn = TURNS.fetch(3)
    question = "¿Con S03.9 te refieres a que no apareció ningún S03 nuevo?"
    raw = turn.fetch("repair_raw").deep_dup
    raw.fetch("symptom")["verification"] = { "span" => 4, "question" => question }
    result, perception, = replay(4, responses: [ turn.fetch("interpreter_raw"), raw ])

    assert perception.pending_reply_unbound
    assert_equal question, perception.diagnosis.verification_question
    assert_question(question, result)
    assert_equal "deferred", Rag::AnswerContract.part_state(result.stored, "p1")
    part = result.stored.pending_question.fetch("parts").first.fetch("id")
    message = "Sí, no apareció ningún S03 nuevo en esos viajes."
    confirmation = raw.except("prior_test").merge(
      "observations" => [ 0 ], "checks" => [ { "span" => 0, "status" => "done", "result_span" => 0 } ],
      "replies" => [ { "part_id" => part, "state" => "complete", "spans" => [ 0 ], "missing" => [] } ],
      "symptom" => { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 }
    )
    closed, = replay(4, message: message, responses: [ confirmation ], from: result.stored.to_h,
      correlation_id: "query:case58-confirmation", draft: %(Confirmaste el resultado de la prueba. <seguimiento accion="cerrar"></seguimiento>))
    assert_equal :answered, closed.result[:route_outcome]
    assert_nil closed.apply_error
    assert closed.next_step.closes?
    assert_nil closed.stored.pending_question
    [ closed.answer, closed.spoken ].each do |text|
      assert_includes text, "dos viajes controlados"
      assert_includes text, "ningún S03 nuevo"
      assert_includes text, "cerrado"
      assert_not_includes text, "S03.9"
      assert_not_includes text, "¿"
    end
  end

  test "an explicit trial ambiguity prevents closure even if the previous part was retired" do
    turn = TURNS.fetch(3)
    question = "¿Con S03.9 te refieres a que no apareció ningún S03 nuevo?"
    raw = turn.fetch("repair_raw").deep_dup
    raw.fetch("symptom")["verification"] = { "span" => 4, "question" => question }
    raw["replies"] = [ { "part_id" => "p1", "state" => "obsolete", "spans" => [ 0, 1 ], "missing" => [],
      "reason" => "La prueba posterior reemplaza la consulta por el registro anterior." } ]

    result, = replay(4, responses: [ raw ])

    assert_question(question, result)
    assert_equal "obsolete", Rag::AnswerContract.part_state(result.stored, "p1")
    assert_not result.next_step.closes?
  end

  private

  def assert_question(question, result)
    assert_equal :answered, result.result[:route_outcome]
    assert_equal :new, result.next_step.action
    assert_nil result.apply_error
    assert_equal question, result.stored.pending_question.fetch("question")
    assert_equal question, Rag::PendingQuestion.question_in(result.answer, locale: :es)
    assert result.spoken.end_with?(question), result.spoken
    [ result.answer, result.spoken ].each { |text| assert_equal 1, text.count("?") }
  end

  def replay(number, responses: nil, draft: nil, message: nil, from: nil, correlation_id: nil)
    turn = TURNS.fetch(number - 1)
    history = TURNS.first(number - 1)
    message ||= turn.fetch("message")
    cid = correlation_id || turn.fetch("correlation_id")
    checkpoint = from || turn.fetch("episode_before")
    now = Time.iso8601(checkpoint.fetch("updated_at"))
    client = Interpreter.new(responses || turn.values_at("interpreter_raw", "repair_raw").compact)

    travel_to now do
      episode = episode_from(checkpoint)
      session = FieldCases::TurnContext.new(active_episode: episode.to_h, conversation_history: history_rows(history))
      perception = Rag::TurnInterpreter.call(turn: message, episode: episode, viewer_account: nil,
        correlation_id: cid, client: client, session: session).perception
      assert perception
      decision = Rag::RoutePolicy.call(previous: episode, perception: perception, focus_count: 2, turn: message)
      Rag::WorkContextReducer.apply!(episode: episode, perception: perception, decision: decision, turn: message,
        correlation_id: cid, now: now)
      session.send(:record_check_outcome!, episode, perception, cid)
      session.send(:remember_diagnostic_turn, cid, perception.diagnosis)
      result = publish_draft(draft || turn.fetch("draft"), turn: turn.merge("correlation_id" => cid), message: message, episode: episode, session: session,
        manufacturer: "Otis", technician_texts: [ message, *history.pluck("message") ])
      step = result.fetch(:next_step)
      web = Object.new.extend(RagQueryConcern)
      guarded = Rag::SourceFidelityGuard.call(answer: result.fetch(:answer),
        evidence_texts: Rag::SourceFidelityGuard.evidence_texts(result[:retrieved_citations]),
        allowed_texts: [ message, *history.pluck("message") ], locale: :es, correlation_id: cid)
      answer = web.send(:sanitize_answer, guarded.fetch(:answer))
      published = web.send(:publish_companion_answer, answer, result, session, locale: :es,
        route_outcome: result[:route_outcome], companion_reason: result[:companion_reason])
      result[:answer] = [ published.presented, step.line ].compact.uniq.join("\n\n") if published.route_outcome == :abstained
      result[:answer] = published.presented if published.route_outcome != :abstained
      result[:route_outcome] = published.route_outcome
      error = Rag::ActiveEpisodeTurn.apply_next_step!(episode, step, cid)
      session.active_episode = episode.to_h
      session.check_outcome = nil
      spoken = FieldCases::SpokenAnswer.call(result.fetch(:answer), session:, correlation_id: cid,
        locale: :es, repeated_question: (step.line if step.repeat?))
      stored = Rag::ActiveEpisode.parse(episode.to_h)
      [ Replay.new(result: result, apply_error: error, spoken: spoken, stored: stored), perception, client ]
    end
  end
end
