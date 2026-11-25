# frozen_string_literal: true

require "test_helper"

class Rag::IndexedComprehensionOwnerTest < ActiveSupport::TestCase
  class InterpreterDouble
    attr_reader :requests

    def initialize(&payload)
      @payload = payload
      @requests = []
    end

    def converse(params)
      request = JSON.parse(params.dig(:messages, 0, :content, 0, :text))
      @requests << request
      schema = params.dig(:tool_config, :tools, 0, :tool_spec, :input_schema, :json)
      input = @payload.call(request.dig("work_context", "spans"))
      unless input.key?("new_work_evidence")
        input["new_work_evidence"] = -1 if schema.dig(:properties, :new_work_evidence, :type) == "integer"
        input["new_work_evidence"] = nil unless input.key?("new_work_evidence")
      end
      block = { "tool_use" => { "name" => "turn_perception", "input" => input } }
      message = Struct.new(:content).new([ block ])
      Struct.new(:output, :usage, :stop_reason).new(Struct.new(:message).new(message), {}, "tool_use")
    end
  end

  test "an indexed report with an empty observation list stays empty" do
    episode, client, events = interpret("AX1 está cerrado") do
      numbered(identities: [ identity("AX1", "mention") ])
    end

    assert_equal 1, client.requests.size
    assert_empty applied(events).fetch("observations")
    assert_empty episode.observations
  end

  test "a continued symptom keeps the supplied follow up move" do
    episode, client, events = interpret("Ahora BX2 no responde") { numbered(move: "follow_up") }

    assert_equal 1, client.requests.size
    assert_equal "follow_up", applied(events).fetch("move")
    assert_equal "query:seed", episode.opened_by
  end

  test "a valid correction replaces the identity but an incomplete correction only retries once" do
    turn = "No es AX1, es BX2."
    corrected, accepted, valid_events = interpret(turn) do
      numbered(move: "correct", identities: [ identity("AX1", "negate"), identity("BX2", "assert") ])
    end
    unchanged, repaired, invalid_events = interpret(turn) do
      numbered(move: "correct", identities: [ identity("BX2", "assert") ])
    end

    assert_equal 1, accepted.requests.size
    assert_empty invalid(valid_events)
    assert_equal [ "BX2" ], corrected.identifiers.pluck("value")
    assert_equal 2, repaired.requests.size
    assert_equal %w[first repair], invalid(invalid_events).pluck("stage")
    assert_includes repaired.requests.last.dig("repair", "errors").pluck("reason"), "correct_without_identity_pair"
    assert_equal [ "AX1" ], unchanged.identifiers.pluck("value")
  end

  test "new work uses a numbered technician declaration and repairs once when it is absent" do
    declaration = "Ahora estoy en otro equipo."
    symptom = "BX2 se detuvo."
    opened, accepted, valid_events = interpret("#{declaration} #{symptom}") do |spans|
      numbered(move: "new_work", new_work_evidence: index(spans, declaration), observations: [ index(spans, symptom) ])
    end
    continued, repaired, invalid_events = interpret(symptom) do |spans|
      numbered(move: "new_work", new_work_evidence: -1, observations: [ index(spans, symptom) ])
    end

    assert_equal 1, accepted.requests.size
    assert_empty invalid(valid_events)
    assert_equal "new_work", applied(valid_events).fetch("move")
    assert_equal "query:current", opened.opened_by
    assert_empty opened.identifiers
    assert_equal [ symptom ], opened.observations.pluck("text")
    assert_equal 2, repaired.requests.size
    assert_equal %w[first repair], invalid(invalid_events).pluck("stage")
    assert_equal [ { "field" => "move", "reason" => "new_work_without_evidence" } ], repaired.requests.last.dig("repair", "errors")
    assert_equal "query:seed", continued.opened_by
    assert_equal [ symptom ], continued.observations.pluck("text")
  end

  test "meta carrying an indexed observation is a contract error" do
    text = "AX1 está cerrado."
    episode, client, events = interpret(text) do |spans|
      numbered(move: "meta", observations: [ index(spans, text) ])
    end

    assert_equal 2, client.requests.size
    assert_equal %w[first repair], invalid(events).pluck("stage")
    assert_includes client.requests.last.dig("repair", "errors").pluck("reason"), "meta_with_observations_or_checks"
    assert_equal [ text ], episode.observations.pluck("text")
  end

  test "an indexed measurement keeps the technician's unit" do
    text = "medí 24 V en AX1"
    episode, client, events = interpret(text) do |spans|
      numbered(observations: [ index(spans, text) ])
    end

    assert_equal 1, client.requests.size
    assert_empty invalid(events)
    assert_equal [ text ], episode.observations.pluck("text")
  end

  test "the contextual prompt describes numbered declarations and uses synthetic designators" do
    with_check_outcome_flag("true") do
      prompt = Rag::TurnInterpreter.system_prompt(contextual: true)
      %w[DCL DOS EA P28 0102].each { |designator| assert_not_includes prompt, designator }
      %w[AX1 BX2 ZX3].each { |designator| assert_includes prompt, designator }
      assert_includes prompt, "Use -1 for absent new_work_evidence"
    end
  end

  private

  def interpret(turn, &payload)
    with_check_outcome_flag("true") do
      isolate_env("HAIKU_QUERY_ANALYSIS_MODE", "owner") do
        user = users(:one)
        kase = FieldCases::Create.call(account: accounts(:legacy), user: user).field_case
        session = FieldCases::TurnContext.build(kase, focus: [])
        now = Time.current
        episode = Rag::ActiveEpisode.open(correlation_id: "query:seed", now: now)
        episode.append_identifier!("AX1", correlation_id: "query:seed")
        session.update!(active_episode: episode.to_h)
        interpreter = InterpreterDouble.new(&payload)
        events = Rag::ValidationCapture.capture do
          session.record_user_turn!(turn, user_id: user.id, correlation_id: "query:current", interpreter_client: interpreter, now: now)
        end
        reloaded = Rag::ActiveEpisode.parse(JSON.parse(JSON.generate(session.active_episode)), now: now)
        [ reloaded, interpreter, events ]
      end
    end
  end

  def numbered(**changes)
    { move: "report", identities: [], observations: [], clarification_target: nil, checks: [], replies: [],
      symptom: { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 }, search: [] }.merge(changes).stringify_keys
  end

  def identity(span, act)
    { "span" => span, "act" => act, "slot_hint" => "designator" }
  end

  def index(spans, text)
    spans.find { |span| span["text"] == text }.fetch("index")
  end

  def applied(events)
    events.find { |event| event["kind"] == "perception_applied" }
  end

  def invalid(events)
    events.select { |event| event["kind"] == "interpreter_invalid" }
  end
end
