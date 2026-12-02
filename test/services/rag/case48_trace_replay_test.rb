# frozen_string_literal: true

require "test_helper"

class Rag::Case48TraceReplayTest < ActiveSupport::TestCase
  TURNS = JSON.parse(Rails.root.join("test/fixtures/files/field_companion/otis_case48_20261202.json").read).fetch("turns")

  class Interpreter
    attr_reader :requests

    def initialize(first, second)
      @responses = [ first, second ]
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

  test "the captured empty binding gets one repair and the completed field result closes the same check" do
    raw = TURNS.fetch("270").fetch("interpreter_raw")
    repaired = raw.merge(
      "replies" => [ { "part_id" => "p3", "state" => "complete", "spans" => [ 1, 2 ], "missing" => [] } ],
      "checks" => [ { "span" => 3, "status" => "not_done", "result_span" => -1 } ],
      "symptom" => { "status" => "cleared_in_test", "symptom_span" => 1, "test_span" => 0 }
    )
    client = Interpreter.new(raw, repaired)
    episode, perception, outcome, step = replay_result(client)

    assert_equal 2, client.requests.size
    assert_equal "p3", client.requests.last.dig("work_context", "open_checks", 0, "part_id")
    assert_includes client.requests.last.dig("repair", "errors").pluck("reason"), "answer_pending_without_reply"
    assert_equal "answer_pending", perception.move
    assert_equal "complete", Rag::AnswerContract.part_state(episode, "p3")
    assert_equal [ "No observé el LED 3D down." ], outcome.unverified.map(&:text)
    assert step.closes?
    assert_nil Rag::ActiveEpisodeTurn.apply_next_step!(episode, step, TURNS.fetch("270").fetch("correlation_id"))
    assert_nil episode.pending_question

    publication = step.publish("Resultado: El SDI se mantuvo estable en ambos viajes. No apareció ningún S03 nuevo.\n\n" \
      "Sin verificar: El LED 3 de DOWN quedó sin verificar.", locale: :es)
    session = FieldCases::TurnContext.new(active_episode: episode.to_h)
    voice = FieldCases::SpokenAnswer.call(publication, session: session,
      correlation_id: TURNS.fetch("270").fetch("correlation_id"), locale: :es)
    assert_includes voice, "No apareció ningún S03 nuevo"
    assert_includes voice, "El LED 3 de DOWN quedó sin verificar"
    assert_not_includes voice, "evento nuevo distinto"
    assert_not_includes voice, "Danebo aplazó"
  end

  test "an unsuccessful repair keeps the observed result and cannot defer the test to an unrelated question" do
    raw = TURNS.fetch("270").fetch("interpreter_raw")
    client = Interpreter.new(raw, raw.merge("move" => "report", "observations" => []))
    episode, perception, outcome, step = replay_result(client)

    assert_equal 2, client.requests.size
    assert_equal "report", perception.move
    assert_includes perception.observations, "El SDI se mantuvo estable en ambos viajes."
    assert outcome.to_trace.fetch("pending_reply_unbound")
    assert_equal [ "p3" ], Rag::AnswerContract.required_checks(episode).pluck("part_id")
    assert step.repeat?
    assert_equal "q3", step.pending.fetch("id")
    assert_equal "pending_reply_unbound", step.reason
    assert_not_includes step.line, "evento nuevo distinto"
  end

  test "speech keeps the published execution condition and omits the discarded intervention" do
    initial = spoken("267")
    assert_includes initial, "léelo en el equipo"
    assert_includes initial, "procedimiento autorizado de tu empresa"

    correction = spoken("268")
    assert_includes correction, "mantener SDI-DIR en 0"
    assert_includes correction, "LED 3 de Down se apagó y S03 no reapareció"
    assert_not_includes correction, "Danebo aplazó"
    assert_not_includes correction, "después de cambiar SDI-DIR según el procedimiento"
  end

  test "speech reads the question republished in the clarification with its older stored correlation" do
    turn = TURNS.fetch("269")
    repeated = turn.dig("checkpoint", "pending_question", "question")
    assert_not_equal turn.fetch("correlation_id"), turn.dig("checkpoint", "pending_question", "asked_cid")
    assert_includes spoken("269", repeated_question: repeated), repeated
    assert_not_includes spoken("269"), repeated
  end

  private

  def replay_result(client)
    turn = TURNS.fetch("270")
    checkpoint = TURNS.fetch("269").fetch("checkpoint")
    now = Time.iso8601(checkpoint.fetch("updated_at"))
    cid = turn.fetch("correlation_id")
    text = turn.fetch("message")
    episode = Rag::ActiveEpisode.parse(checkpoint, now:)
    session = FieldCases::TurnContext.new(active_episode: episode.to_h)
    perception = Rag::TurnInterpreter.call(turn: text, episode: episode, viewer_account: nil,
      correlation_id: cid, client: client, session: session).perception
    decision = Rag::RoutePolicy.call(previous: episode, perception: perception, focus_count: 2, turn: text)
    Rag::WorkContextReducer.apply!(episode: episode, perception: perception, decision: decision,
      turn: text, correlation_id: cid, now: now)
    session.send(:record_check_outcome!, episode, perception, cid)
    outcome = session.check_outcome
    next_step = Rag::NextStep.new(episode: episode, outcome: outcome, diagnosis: perception.diagnosis,
      sources: [], technician_texts: [ text ], photo_context: nil, correlation_id: cid, locale: :es)
    step = next_step.call(Rag::FollowupQuestion.extract(turn.fetch("draft")))
    [ episode, perception, outcome, step ]
  end

  def spoken(number, repeated_question: nil)
    turn = TURNS.fetch(number)
    checkpoint = turn.fetch("checkpoint")
    history = TURNS.values.take_while { |item| item != turn }.flat_map do |item|
      [ { "role" => "user", "content" => item.fetch("message"), "correlation_id" => item.fetch("correlation_id") },
        { "role" => "assistant", "content" => item.fetch("published_text"), "correlation_id" => item.fetch("correlation_id") } ]
    end
    travel_to Time.iso8601(checkpoint.fetch("updated_at")) do
      session = FieldCases::TurnContext.new(active_episode: checkpoint, conversation_history: history)
      FieldCases::SpokenAnswer.call(turn.fetch("published_text"), session: session,
        correlation_id: turn.fetch("correlation_id"), locale: :es, repeated_question:)
    end
  end
end
