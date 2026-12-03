# frozen_string_literal: true

require "test_helper"
require_relative "../../support/case_capture_replay"

class Rag::Case53TraceReplayTest < ActiveSupport::TestCase
  include CaseCaptureReplay

  TURNS = CaseCaptureReplay.load_capture("otis_case53_20261203.json").fetch("turns")

  class Interpreter
    attr_reader :requests

    def initialize(*responses)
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

  test "the captured repair keeps its valid classification despite the unresolved binding" do
    result, perception, client = replay_capture(5)
    assert_equal 2, client.requests.size
    assert_equal "cleared_in_test", perception.diagnosis.status
    assert perception.pending_reply_unbound
    assert_equal "pending_reply_unbound", result.next_step.reason
    assert_equal TURNS[4].fetch("published"), result.answer
    assert_equal TURNS[4].fetch("spoken"), result.spoken
  end

  test "a partial report narrows the question without reopening the work already done" do
    raw = TURNS[1].fetch("interpreter_raw").deep_dup
    raw["checks"].last.merge!("status" => "not_done", "result_span" => -1)
    question = "¿Tienes un registro de la asignación esperada de ambos canales?"
    raw["replies"].first["next_question"] = question
    result, = replay_capture(2, responses: [ raw ])

    assert_nil result.apply_error
    assert_equal "p1", result.stored.pending_question.fetch("parts").first.fetch("id")
    assert_equal "partial", Rag::AnswerContract.part_state(result.stored, "p1")
    assert_equal "S03", result.stored.fact("fault_code").fetch("value")
    assert_includes result.stored.checks.pluck("status"), "not_done"
    assert_question(question, result)
  end

  test "the current mapping completes the inspection and a request for the reference needs no manual attribution" do
    raw = TURNS[2].fetch("interpreter_raw").deep_dup
    question = "¿Tienes un plano o registro con la asignación esperada de los canales?"
    raw["replies"].first.merge!("state" => "complete", "missing" => [], "next_question" => question)
    result, = replay_capture(3, responses: [ raw ])

    assert_nil result.apply_error
    assert_equal "complete", Rag::AnswerContract.part_state(result.stored, "p1")
    assert_includes result.answer, "todavía no se puede afirmar que estén cruzados"
    assert_question(question, result)
  end

  test "a trial with ambiguous readings advances to a single missing outcome and stores the auxiliary check" do
    result = trial_with_one_missing_result
    question = "¿El indicador SDI dejó de parpadear en ambos viajes?"

    assert_nil result.apply_error
    assert_equal "obsolete", Rag::AnswerContract.part_state(result.stored, "p1")
    assert_includes result.stored.checks.pluck("result"), "Revisé el registro al terminar y no apareció ningún S03 nuevo."
    assert_includes result.stored.checks.map { |row| row.values_at("status", "subject") }, [ "not_done", "No observé el LED 3 de down." ]
    assert_question(question, result)
  end

  test "an accepted retirement in repair closes the reported test even with the captured stale draft" do
    turn = TURNS[4]
    repaired = retired_reply(turn)
    result, perception, client = replay_capture(5, responses: [ turn.fetch("interpreter_raw"), repaired ])

    assert_equal 2, client.requests.size
    assert_not perception.pending_reply_unbound
    assert_nil result.apply_error
    assert_equal :close, result.next_step.action
    assert_nil result.stored.pending_question
    assert_equal "obsolete", Rag::AnswerContract.part_state(result.stored, "p1")
    [ result.answer, result.spoken ].each do |text|
      assert_includes text, "dejó de parpadear"
      assert_not_includes text, "¿"
      assert_not_includes text, "viajes normales"
    end
  end

  test "answering the refined check keeps both reported outcomes and the unverified reading" do
    previous = trial_with_one_missing_result
    part = previous.stored.pending_question.fetch("parts").first.fetch("id")
    raw = TURNS[4].fetch("repair_raw").merge("replies" => [
      { "part_id" => part, "state" => "complete", "spans" => [ 0 ], "missing" => [] }
    ])
    result, = replay_capture(5, responses: [ raw ], from: previous.stored.to_h)

    assert_nil result.apply_error
    assert_equal :close, result.next_step.action
    assert_nil result.stored.pending_question
    assert_includes result.stored.checks.pluck("result"), "Revisé el registro al terminar y no apareció ningún S03 nuevo."
    [ result.answer, result.spoken ].each do |text|
      assert_includes text, "dejó de parpadear"
      assert_includes text, "ningún S03 nuevo"
      assert_includes text, "No observé el LED 3 de down"
      assert_not_includes text, "¿"
      assert_not_includes text, "viajes normales"
    end
  end

  test "retiring a diagnostic part does not close another required safety part" do
    checkpoint = TURNS[4].fetch("episode_before").deep_dup
    checkpoint.fetch("replies") << { "id" => "r3", "q" => "q2", "p" => "p2", "state" => "partial",
      "purpose" => "safety", "cid" => TURNS[2].fetch("correlation_id"), "asked_cid" => TURNS[1].fetch("correlation_id") }
    checkpoint["id_seq"] = { "q" => 2, "p" => 2, "r" => 3 }
    result, = replay_capture(5, responses: [ retired_reply(TURNS[4]) ], from: checkpoint)
    assert_not result.next_step.closes?
    assert_includes Rag::AnswerContract.required_checks(result.stored).pluck("purpose"), "safety"
  end

  private

  def assert_question(question, result)
    assert_equal question, result.stored.pending_question.fetch("question")
    assert_equal question, Rag::PendingQuestion.question_in(result.answer, locale: :es)
    assert result.spoken.end_with?(question), result.spoken
  end

  def trial_with_one_missing_result
    raw = TURNS[3].fetch("repair_raw").deep_dup
    raw["replies"] = [ { "part_id" => "p1", "state" => "obsolete", "spans" => [ 0, 1 ], "missing" => [],
      "reason" => "La corrección ya se aplicó y los viajes ya se hicieron.",
      "next_question" => "¿El indicador SDI dejó de parpadear en ambos viajes?" } ]
    raw["checks"] = [ { "span" => 3, "status" => "done", "result_span" => 3 },
      { "span" => 4, "status" => "not_done", "result_span" => -1 } ]
    replay_capture(4, responses: [ raw ]).first
  end

  def retired_reply(turn)
    turn.fetch("repair_raw").merge("replies" => [ { "part_id" => "p1", "state" => "obsolete", "spans" => [ 0 ],
      "missing" => [], "reason" => "La prueba posterior ya confirma el resultado que motivó la inspección." } ])
  end

  def replay_capture(number, responses: nil, draft: nil, from: nil)
    turn = TURNS.fetch(number - 1)
    history = TURNS.first(number - 1)
    message = turn.fetch("message")
    cid = turn.fetch("correlation_id")
    checkpoint = from || turn.fetch("episode_before")
    now = Time.iso8601(checkpoint.fetch("updated_at"))
    client = Interpreter.new(*(responses || turn.values_at("interpreter_raw", "repair_raw").compact))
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
      result = publish_draft(draft || turn.fetch("draft"), turn:, message:, episode:, session:,
        manufacturer: "Otis", technician_texts: [ message, *history.pluck("message") ])
      step = result.fetch(:next_step)
      error = Rag::ActiveEpisodeTurn.apply_next_step!(episode, step, cid)
      session.active_episode = episode.to_h
      session.check_outcome = nil
      spoken = FieldCases::SpokenAnswer.call(result.fetch(:answer), session:, correlation_id: cid,
        locale: :es, repeated_question: (step.line if step.repeat?))
      [ Replay.new(result: result, apply_error: error, spoken: spoken, stored: Rag::ActiveEpisode.parse(episode.to_h)), perception, client ]
    end
  end
end
