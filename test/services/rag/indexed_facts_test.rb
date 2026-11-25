# frozen_string_literal: true

require "test_helper"
require "support/numbered_interpreter_fixture"

class Rag::IndexedFactsTest < ActiveSupport::TestCase
  class InterpreterDouble
    attr_reader :requests

    def initialize(&payload)
      @payload = payload
      @requests = []
    end

    def converse(params)
      request = JSON.parse(params.dig(:messages, 0, :content, 0, :text))
      @requests << request
      input = @payload.call(request.dig("work_context", "spans"))
      block = { "tool_use" => { "name" => "turn_perception", "input" => input } }
      message = Struct.new(:content).new([ block ])
      Struct.new(:output, :usage, :stop_reason).new(Struct.new(:message).new(message), {}, "tool_use")
    end
  end

  test "numbered event intervention and result survive reload after one interpretation" do
    turn = "Con la compuerta trabada, AX1 quedó abierto. No verifiqué BX2. Ajusté AX1 y la maniobra se completó."
    facts = [ "Con la compuerta trabada, AX1 quedó abierto.", "Ajusté AX1", "la maniobra se completó." ]
    episode, _perception, client, events = interpret(turn) do |spans|
      numbered(observations: facts.map { |text| index(spans, text) },
        checks: [ check(spans, "No verifiqué BX2.", "not_done") ])
    end

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    assert_equal facts, episode.observations.pluck("text")
    assert_equal [ "No verifiqué BX2.", "not_done" ], episode.checks.sole.values_at("subject", "status")
  end

  test "adjacent checks keep their own subjects and result after reload" do
    episode, _perception, client, events = interpret("No verifiqué AX1, BX2 quedó cerrado.") do |spans|
      numbered(checks: [ check(spans, "No verifiqué AX1,", "not_done"),
                         check(spans, "BX2 quedó cerrado.", "done", result: "BX2 quedó cerrado.") ])
    end

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    assert_equal [ [ "No verifiqué AX1,", "not_done", nil ], [ "BX2 quedó cerrado.", "done", "BX2 quedó cerrado." ] ],
      episode.checks.map { |row| row.values_at("subject", "status", "result") }
  end

  test "photo indices cannot become technician observations or check results" do
    photo = Rag::ActivePhotoContext.new(status: "loaded", field_photo_id: 1, correlation_id: "photo:trial",
      projection: { "summary" => "Se distingue ZX3.", "relevance_to_goal" => "relevant" })
    long_check = "#{"Se mantuvo " * 11}la posición."
    episode, perception, client, events = interpret("AX1 quedó abierto. #{long_check}", photo: photo) do |spans|
      visual = index(spans, "Se distingue ZX3.")
      long = index(spans, long_check)
      numbered(observations: [ visual, 0 ], checks: [
        { "span" => 0, "status" => "done", "result_span" => visual },
        { "span" => long, "status" => "done", "result_span" => long }
      ])
    end

    assert_equal 2, client.requests.size
    assert_equal [ "AX1 quedó abierto." ], episode.observations.pluck("text")
    assert_equal [ "AX1 quedó abierto.", "done", nil ], perception.checks.sole.values_at("subject", "status", "result")
    assert_equal [
      [ "observations[0]", "invalid_technician_span" ], [ "checks[0].result_span", "invalid_technician_span" ],
      [ "checks[1].span", "span_over_length" ], [ "checks[1].result_span", "span_over_length" ]
    ], invalid(events).last.fetch("reasons").map { |entry| entry.values_at("field", "reason") }
  end

  test "an invalid result leaves the associated check and other results intact" do
    episode, _perception, client, events = interpret("Ajusté AX1. BX2 quedó cerrado.") do |spans|
      numbered(checks: [
        check(spans, "Ajusté AX1.", "done").merge("result_span" => spans.length),
        check(spans, "BX2 quedó cerrado.", "done", result: "BX2 quedó cerrado.")
      ])
    end

    assert_equal 2, client.requests.size
    assert_equal %w[first repair], invalid(events).pluck("stage")
    assert_equal [ { "field" => "checks[0].result_span", "reason" => "invalid_technician_span" } ],
      invalid(events).last.fetch("reasons")
    assert_equal [ [ "Ajusté AX1.", "done", nil ], [ "BX2 quedó cerrado.", "done", "BX2 quedó cerrado." ] ],
      episode.checks.map { |row| row.values_at("subject", "status", "result") }
  end

  test "the recorded reading with a typing dot retains its literal fragment and correlation" do
    turn = "Medi 26 grados en el.ambiente junto a AX1 . BX2 cubierto de polvo"
    tool = { "move" => "report", "assertions" => [], "observations" => [ "Medí 26 grados en el ambiente junto a AX1" ],
      "clarification_target" => nil }
    episode, _perception, client, events = interpret(turn) do |spans|
      NumberedInterpreterFixture.adapt(tool, { "turn" => turn, "work_context" => { "spans" => spans } })
    end

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    reading = episode.observations.sole
    assert_equal [ "Medi 26 grados en el.ambiente junto a AX1", "query:trial" ], reading.values_at("text", "correlation_id")
  end

  test "a paraphrased identity and an unknown hint leave field drops without repair" do
    _episode, perception, client, events = interpret("AX1 quedó abierto.") do
      numbered(identities: [
        { "span" => "BX2", "act" => "assert", "slot_hint" => "designator" },
        { "span" => "AX1", "act" => "mention", "slot_hint" => "ZX3" }
      ])
    end

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    assert_not_includes perception.identities.map(&:span), "BX2"
    drops = events.find { |row| row["kind"] == "interpreter_field_drops" }.fetch("field_drops")
    assert_includes drops, { "field" => "identities[0].span", "reason" => "not_literal" }
    assert_includes drops, { "field" => "slot_hint", "reason" => "unknown_hint" }
  end

  test "one repair leaves valid facts intact when an index still does not exist" do
    episode, _perception, client, events = interpret("AX1 quedó abierto.") do |spans|
      numbered(observations: [ spans.length, 0 ], checks: [ check(spans, "AX1 quedó abierto.", "done") ])
    end

    assert_equal 2, client.requests.size
    assert_equal %w[first repair], invalid(events).pluck("stage")
    assert_equal [ { "field" => "observations[0]", "reason" => "invalid_technician_span" } ],
      client.requests.last.dig("repair", "errors")
    assert_equal [ "AX1 quedó abierto." ], episode.observations.pluck("text")
    assert_equal [ "AX1 quedó abierto.", "done" ], episode.checks.sole.values_at("subject", "status")
  end

  test "distinct symptom and test fragments preserve numbered observations and allow closing" do
    text = "AX1 quedó abierto. Se completó la maniobra. El ruido cesó."
    episode, perception, client, events = interpret(text) do |spans|
      symptom = index(spans, "El ruido cesó.")
      functional_test = index(spans, "Se completó la maniobra.")
      numbered(observations: [ 0, symptom, functional_test ],
        symptom: { "status" => "cleared_in_test", "symptom_span" => symptom, "test_span" => functional_test })
    end

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    assert_equal [ "AX1 quedó abierto.", "El ruido cesó.", "Se completó la maniobra." ], episode.observations.pluck("text")
    assert perception.diagnosis.cleared_in_test?
    assert_includes Rag::NextStep.offer(episode: episode, outcome: nil, diagnosis: perception.diagnosis).fetch(:actions), "cerrar"
  end

  private

  def interpret(turn, photo: nil, &payload)
    with_check_outcome_flag("true") do
      isolate_env("HAIKU_QUERY_ANALYSIS_MODE", "owner") do
        now = Time.current
        cid = photo&.correlation_id || "query:trial"
        episode = Rag::ActiveEpisode.open(correlation_id: cid, now: now)
        session = FieldCases::TurnContext.new(conversation_history: [], active_episode: episode.to_h)
        client = InterpreterDouble.new(&payload)
        result = nil
        events = Rag::ValidationCapture.capture do
          result = Rag::TurnInterpreter.call(turn: turn, episode: episode, viewer_account: nil,
            correlation_id: cid, client: client, session: session, active_photo_context: photo)
        end
        assert_equal "ok", result.status, result.inspect
        perception = result.perception
        decision = Rag::RoutePolicy.call(previous: episode, perception: perception, turn: turn, focus_count: 1)
        Rag::WorkContextReducer.apply!(episode: episode, perception: perception, decision: decision,
          turn: turn, correlation_id: cid, now: now, photo_context: photo)
        [ Rag::ActiveEpisode.parse(JSON.parse(JSON.generate(episode.to_h))), perception, client, events ]
      end
    end
  end

  def check(spans, subject, status, result: nil)
    { "span" => index(spans, subject), "status" => status, "result_span" => result ? index(spans, result) : -1 }
  end

  def index(spans, text)
    spans.find { |span| span["text"] == text }.fetch("index")
  end

  def invalid(events)
    events.select { |row| row["kind"] == "interpreter_invalid" }
  end

  def numbered(**changes)
    { move: "report", identities: [], observations: [], clarification_target: nil, new_work_evidence: -1, checks: [], replies: [],
      symptom: { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 }, search: [] }.merge(changes).stringify_keys
  end
end
