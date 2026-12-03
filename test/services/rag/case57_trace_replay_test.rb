# frozen_string_literal: true

require "test_helper"
require_relative "../../support/case_capture_replay"

class Rag::Case57TraceReplayTest < ActiveSupport::TestCase
  include CaseCaptureReplay

  TURNS = CaseCaptureReplay.load_capture("otis_case57_20261203.json").fetch("turns")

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

  test "the archived second turn shows where the side hypothesis entered the conversation" do
    result, = replay(2)

    assert_nil result.apply_error
    assert_equal "complete", Rag::AnswerContract.part_state(result.stored, "p1")
    assert_includes result.stored.checks.pluck("result"), "Ambos conductores tienen continuidad"
    assert_includes result.stored.observations.pluck("text"), "Después de un viaje con parpadeo del SDI, apareció un S03 nuevo y quedó encendido el LED 3 de down."
    assert_equal TURNS.fetch(1).fetch("published"), result.answer
    assert_equal TURNS.fetch(1).fetch("spoken"), result.spoken
  end

  test "the interpreter carries the next discriminating datum even when the inspection is complete" do
    raw = TURNS.fetch(1).fetch("interpreter_raw").deep_dup
    question = "¿A qué conector llega cada canal del encoder de rescate?"
    raw.fetch("replies").first["next_question"] = question

    result, = replay(2, responses: [ raw ])

    assert_equal "complete", Rag::AnswerContract.part_state(result.stored, "p1")
    assert_question(question, result)
  end

  test "the captured failed repair keeps the trial and cannot publish an older question or guess an identifier" do
    result, perception, client = replay(4)

    assert_equal 2, client.requests.size
    assert perception.pending_reply_unbound
    assert perception.diagnosis.cleared_in_test?
    assert_nil result.apply_error
    assert_equal :hold, result.next_step.action
    assert_nil result.stored.pending_question
    assert_equal "deferred", Rag::AnswerContract.part_state(result.stored, "p2")
    assert_empty Rag::AnswerContract.required_checks(result.stored)
    assert_equal "technician", result.stored.replies.find { |row| row["p"] == "p2" }.fetch("src")
    assert_includes result.stored.observations.pluck("text"), "Y no apareció ningún S039."
    assert_includes result.stored.checks.pluck("result"), "En ambos, la dirección leída coincidió con la ordenada y el SDI dejó el parpadear ."
    [ result.answer, result.spoken ].each do |text|
      assert_includes text, "la dirección leída coincidió"
      assert_not_includes text, "retrocede"
      assert_not_includes text, "no apareció S03"
      assert_not_includes text, "¿"
    end
  end

  test "a review of the dictation leaves only the ambiguous primary result pending" do
    turn = TURNS.fetch(3)
    question = "¿Confirmas que el código que no volvió fue S03?"
    raw = trial_reply(turn.fetch("message"), question: question)
    result, = replay(4, responses: [ turn.fetch("interpreter_raw"), raw ])

    assert_equal "obsolete", Rag::AnswerContract.part_state(result.stored, "p2")
    assert_includes result.stored.observations.pluck("text"), "Y no apareció ningún S039."
    assert_question(question, result)
    [ result.answer, result.spoken ].each do |text|
      assert_not_includes text, "no apareció S03"
      assert_not_includes text, "LED DOWN"
    end

    confirmation = "Confirmo que el S03 no volvió durante los dos viajes controlados."
    reply = raw.merge(
      "observations" => [ 0 ], "checks" => [ done_check(0) ],
      "replies" => [ { "part_id" => result.stored.pending_question.fetch("parts").first.fetch("id"),
        "state" => "complete", "spans" => [ 0 ], "missing" => [] } ],
      "symptom" => { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 }
    )
    # This confirmation has its own correlation id. The earlier trial results
    # were stored under turn 4 and must survive closing on this shorter reply.
    confirmed, = replay(4, responses: [ reply ], message: confirmation, from: result.stored.to_h,
      correlation_id: "query:case57-confirmation", draft: "Confirmaste que el S03 no volvió en los dos viajes controlados.")
    assert_nil confirmed.apply_error
    assert_equal :close, confirmed.next_step.action
    assert_nil confirmed.stored.pending_question
    assert_includes confirmed.stored.checks.pluck("result"), "Confirmo que el S03 no volvió durante los dos viajes controlados."
    [ confirmed.answer, confirmed.spoken ].each do |text|
      assert_includes text, "S03 no volvió"
      assert_includes text, "la dirección leída coincidió"
      assert_not_includes text, "¿"
    end
  end

  test "a complete trial retires the old hypothesis and closes with the outcomes already reported" do
    turn = TURNS.fetch(3)
    message = turn.fetch("message").sub("el SDI estaba apagado", "el LED 3 de DOWN estaba apagado").sub("S039", "S03")
    raw = trial_reply(message)
    raw["checks"] += [
      done_check(span(message, "Al terminar, el LED 3 de DOWN estaba apagado.")),
      done_check(span(message, "Y no apareció ningún S03."))
    ]

    result, = replay(4, responses: [ raw ], message: message)
    assert_nil result.apply_error
    assert_equal :close, result.next_step.action
    assert_nil result.stored.pending_question
    assert_equal "obsolete", Rag::AnswerContract.part_state(result.stored, "p2")
    [ result.answer, result.spoken ].each do |text|
      assert_includes text, "dos viajes controlados"
      assert_includes text, "ningún S03"
      assert_not_includes text, "¿"
    end
  end

  private

  def assert_question(question, result)
    assert_nil result.apply_error
    assert_equal :new, result.next_step.action
    assert_equal question, result.stored.pending_question.fetch("question")
    assert_equal question, Rag::PendingQuestion.question_in(result.answer, locale: :es)
    assert result.spoken.end_with?(question), result.spoken
    [ result.answer, result.spoken ].each { |text| assert_equal 1, text.count("?") }
  end

  def span(message, fragment)
    Rag::TurnSpans.new(message).to_prompt.find { |row| row.fetch("text") == fragment }.fetch("index")
  end

  def done_check(index)
    { "span" => index, "status" => "done", "result_span" => index }
  end

  def trial_reply(message, question: nil)
    TURNS.fetch(3).fetch("repair_raw").merge(
      "replies" => [ { "part_id" => "p2", "state" => "obsolete", "spans" => [ 0, 1 ], "missing" => [],
        "reason" => "La prueba posterior responde el objetivo de la comprobación anterior.", "next_question" => question }.compact ],
      "symptom" => { "status" => "cleared_in_test", "symptom_span" => span(message, "el SDI dejó el parpadear ."), "test_span" => 1 }
    )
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
