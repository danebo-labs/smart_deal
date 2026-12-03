# frozen_string_literal: true

require "test_helper"
require_relative "../../support/case_capture_replay"
require_relative "../../support/field_case_history_helper"

class Rag::Case55DecisionReplayTest < ActiveSupport::TestCase
  include CaseCaptureReplay
  include FieldCaseHistoryHelper

  TURNS = CaseCaptureReplay.load_capture("otis_case55_20261203.json").fetch("turns")
  REFERENCE_QUESTION = "¿Qué asignación de los canales A y B figura en el registro de la última operación correcta de este equipo?"

  test "the interpreted decision gap replaces the captured draft while keeping the inspection complete" do
    result = replay(3, raw: blocked_reply)

    assert_nil result.apply_error
    assert_equal "complete", Rag::AnswerContract.part_state(result.stored, "p2")
    assert_includes result.stored.observations.pluck("text"), "A llega a P7.5 y B llega a P7.4."
    assert_equal :new, result.next_step.action
    assert_equal "intervention_blocked", result.next_step.reason
    assert_equal REFERENCE_QUESTION, result.stored.pending_question.fetch("question")
    assert_empty result.result.fetch(:citations)
    [ result.answer, result.spoken ].each do |text|
      assert_includes text, REFERENCE_QUESTION
      assert_not_includes text, "Tu hallazgo coincide"
      assert_not_includes text, "Tras la corrección y un viaje"
      assert_not_includes text, "Avísame cuál aplicaste"
    end
  end

  test "an attributed question cannot override the block or publish the captured trial" do
    result = replay(3, raw: blocked_reply(question: "Según el manual, ¿qué conductor corresponde al canal A? [12]"))

    assert_nil result.apply_error
    assert_equal :none, result.next_step.action
    assert_nil result.stored.pending_question
    assert_includes result.answer, "Falta confirmar un dato del equipo"
    assert_not_includes result.answer, "¿"
    assert_not_includes result.answer, "Tu hallazgo coincide"
    assert_not_includes result.spoken, "Tras la corrección"
  end

  test "the saved turn carries the focused question in its checkpoint, display, and spoken response" do
    result = replay(3, raw: blocked_reply)
    turn = TURNS.fetch(2)
    travel_to Time.iso8601(result.stored.updated_at) do
      with_shared_session(false) do
        kase = open_case
        kase.update!(episode_id: result.stored.episode_id)
        admission = admit(kase, message: turn.fetch("message"), correlation_id: turn.fetch("correlation_id"), locale: "es")
        assert admission.ok?, admission.error.inspect

        publisher = FieldCases::TextTurn.new(admission, account: kase.account, user: kase.user)
        context = publisher.context
        context.update!(active_episode: result.stored.to_h)
        closed = publisher.complete({ answer: result.answer, citations: [], provenance_segments: [] },
          context, prompt_reply: result.answer, next_step: result.next_step)

        assert closed.ok?, closed.error.inspect
        stored = Rag::ActiveEpisode.parse(kase.reload.technical_state)
        assert_equal "complete", Rag::AnswerContract.part_state(stored, "p2")
        assert_equal REFERENCE_QUESTION, stored.pending_question.fetch("question")
        assert_equal result.answer, closed.turn.reload.response.fetch("published_text")
        assert_equal result.spoken, closed.turn.response.fetch("spoken")
      end
    end
  end

  test "a subsequent reported intervention and verified result can still close the trial" do
    previous = replay(3, raw: blocked_reply)
    part = previous.stored.pending_question.fetch("parts").first.fetch("id")
    raw = TURNS[3].fetch("interpreter_raw").merge("replies" => [
      { "part_id" => part, "state" => "obsolete", "spans" => [ 0, 1, 2 ], "missing" => [],
        "reason" => "El técnico ya informa una intervención y el resultado de su prueba." }
    ])
    result = replay(4, raw:, from: previous.stored.to_h)

    assert_nil result.apply_error
    assert result.next_step.closes?
    assert_nil result.stored.pending_question
    [ result.answer, result.spoken ].each do |text|
      assert_includes text, "dejó de parpadear"
      assert_includes text, "ningún S03 nuevo"
      assert_not_includes text, "¿"
    end
  end

  test "a diagnosis does not replace an outstanding safety check" do
    checkpoint = TURNS[2].fetch("episode_before").deep_dup
    checkpoint.fetch("replies") << { "id" => "r3", "q" => "q3", "p" => "p3", "state" => "partial", "purpose" => "safety",
      "cid" => TURNS[1].fetch("correlation_id"), "asked_cid" => TURNS[0].fetch("correlation_id") }
    checkpoint["id_seq"] = { "q" => 3, "p" => 3, "r" => 3 }
    result = replay(3, raw: blocked_reply, from: checkpoint)

    assert_not result.next_step.closes?
    assert_includes Rag::AnswerContract.required_checks(result.stored).pluck("purpose"), "safety"
    assert_not_includes result.answer, "Tu hallazgo coincide"
    assert_not_includes result.answer, REFERENCE_QUESTION
  end

  private

  def blocked_reply(question: REFERENCE_QUESTION)
    TURNS[2].fetch("interpreter_raw").deep_dup.tap do |raw|
      raw.fetch("replies").sole.merge!("blocks_intervention" => true, "next_question" => question)
    end
  end

  def replay(number, **overrides)
    replay_turn(TURNS.fetch(number - 1), history: TURNS.first(number - 1), **overrides)
  end
end
