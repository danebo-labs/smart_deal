# frozen_string_literal: true

require "test_helper"
require_relative "../../support/case_capture_replay"

class Rag::Case59LiveReplayTest < ActiveSupport::TestCase
  include CaseCaptureReplay

  CAPTURE = CaseCaptureReplay.load_capture("otis_case59_live_20261203.json")
  TURNS = CAPTURE.fetch("turns")
  RESULTS = [ "dirección leída coincidió", "dejó de parpadear", "estaba apagado", "ningún S03 nuevo" ].freeze

  test "the captured demo recommends on the turn that supplies the operating reference" do
    turn = TURNS.fetch(2)
    result = replay_turn(turn, history: TURNS.first(2))

    assert_nil result.apply_error
    assert_equal :new, result.next_step.action
    assert_includes result.answer.downcase, "recomendación"
    assert_includes result.answer.downcase, "p7.4"
    assert_includes result.spoken.downcase, "p7.5"
    assert_includes result.spoken.downcase, "después de restablecer"
    assert_equal result.next_step.pending.fetch("question"), result.stored.pending_question.fetch("question")
  end

  test "the captured trial retains the outcomes and closes in web and speech without a further question" do
    result = replay_turn(TURNS.fetch(3), history: TURNS.first(3))

    assert result.perception.diagnosis.trial_complete?
    assert_empty Rag::AnswerContract.required_checks(result.stored)
    assert_nil result.apply_error
    assert result.next_step.closes?
    assert_nil result.stored.pending_question

    web = Object.new.extend(RagQueryConcern)
    answer = web.send(:sanitize_answer, result.answer)
    published = web.send(:publish_companion_answer, answer, result.result, result.session,
      locale: :es, route_outcome: result.result[:route_outcome], companion_reason: result.result[:companion_reason])
    assert_equal :answered, published.route_outcome
    [ published.presented, result.spoken ].each do |text|
      RESULTS.each { |outcome| assert_includes text, outcome }
      assert_includes text, "dos viajes controlados"
      assert_not_includes text, "¿"
    end
    stored_text = (result.stored.observations.pluck("text") + result.stored.checks.pluck("result")).compact.join(" ")
    RESULTS.each { |outcome| assert_includes stored_text, outcome }
  end

  test "the spoken closure does not describe the reported trial as unverified when its prior question was left unbound" do
    result = replay_turn(CAPTURE.fetch("closure_without_reply"), history: TURNS.first(3))

    assert result.next_step.closes?
    assert_nil result.stored.pending_question
    assert_includes result.stored.replies.pluck("src"), "status"
    RESULTS.each { |outcome| assert_includes result.spoken, outcome }
    assert_not_includes result.spoken, "sin verificar"
    assert_not_includes result.spoken, "¿"
  end

  test "an unclassified report gets one internal review before the previous question is repeated" do
    turn = TURNS.fetch(3)
    replies = [ turn.fetch("misclassified_interpreter_raw"), turn.fetch("interpreter_raw") ]
    requests = []
    client = Object.new
    client.define_singleton_method(:converse) do |params|
      requests << JSON.parse(params.dig(:messages, 0, :content, 0, :text))
      block = { "tool_use" => { "name" => "turn_perception", "input" => replies.fetch(requests.length - 1) } }
      message = Struct.new(:content).new([ block ])
      Struct.new(:output, :usage, :stop_reason).new(Struct.new(:message).new(message), {}, "tool_use")
    end
    episode = episode_from(turn.fetch("episode_before"))
    session = FieldCases::TurnContext.new(active_episode: episode.to_h, conversation_history: history_rows(TURNS.first(3)))
    outcome = Rag::TurnInterpreter.call(turn: turn.fetch("message"), episode: episode, viewer_account: nil,
      correlation_id: turn.fetch("correlation_id"), client: client, session: session)

    assert_equal 2, requests.size
    assert_equal "review_reported_checks", requests.last.dig("repair", "errors", 0, "reason")
    assert outcome.perception.diagnosis.trial_complete?
  end

  # Field pilot 2026-12-11: «no» was read as the answer but bound to no part,
  # so the same question came back. The interpreter gets one review.
  test "a bare reply read as the answer but bound to no part gets one internal review" do
    turn = TURNS.fetch(3)
    unbound = turn.fetch("interpreter_raw").merge(
      "move" => "answer_pending", "replies" => [], "observations" => [], "checks" => [],
      "symptom" => { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 }
    )
    replies = [ unbound, unbound ]
    requests = []
    client = Object.new
    client.define_singleton_method(:converse) do |params|
      requests << JSON.parse(params.dig(:messages, 0, :content, 0, :text))
      block = { "tool_use" => { "name" => "turn_perception", "input" => replies.fetch(requests.length - 1) } }
      message = Struct.new(:content).new([ block ])
      Struct.new(:output, :usage, :stop_reason).new(Struct.new(:message).new(message), {}, "tool_use")
    end
    episode = episode_from(turn.fetch("episode_before"))
    session = FieldCases::TurnContext.new(active_episode: episode.to_h, conversation_history: history_rows(TURNS.first(3)))
    Rag::TurnInterpreter.call(turn: "no", episode: episode, viewer_account: nil,
      correlation_id: turn.fetch("correlation_id"), client: client, session: session)

    assert_equal 2, requests.size
    assert_equal "short_reply_unbound", requests.last.dig("repair", "errors", 0, "reason")
    assert_includes requests.last.dig("repair", "instruction"), "bound it to no part"
  end

  test "the same trial cannot satisfy an outstanding safety question" do
    turn = TURNS.fetch(3).deep_dup
    turn.fetch("episode_before").fetch("pending_question")["purpose"] = "safety"
    turn.fetch("interpreter_raw")["replies"] = []
    result = replay_turn(turn, history: TURNS.first(3))

    assert_not result.next_step.closes?
    assert_includes Rag::AnswerContract.required_checks(result.stored).pluck("purpose"), "safety"
  end
end
