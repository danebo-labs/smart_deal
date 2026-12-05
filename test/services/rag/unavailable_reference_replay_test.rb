# frozen_string_literal: true

require "test_helper"
require_relative "../../support/case_capture_replay"
require_relative "../../support/field_unavailable_replay"

class Rag::UnavailableReferenceReplayTest < ActiveSupport::TestCase
  include CaseCaptureReplay

  QUESTION = FieldUnavailableReplay::QUESTION
  REPORT = FieldUnavailableReplay::DECLARATION
  ALTERNATIVE = "¿Qué borne indica la etiqueta original del cable?"

  test "the evidence ledger retains the unavailable reference and publication asks for the accessible alternative" do
    result = replay(alternative: ALTERNATIVE, blocked: true)

    assert_nil result.apply_error
    assert_equal :new, result.next_step.action
    assert result.next_step.intervention_blocked
    assert_equal ALTERNATIVE, result.stored.pending_question.fetch("question")
    assert_equal "unknown", Rag::AnswerContract.part_state(result.stored, "p1")
    assert_not_equal "p1", result.stored.pending_question.fetch("parts").sole.fetch("id")
    assert_equal REPORT.split(". ").first + ".", Rag::AnswerContract.reply_slice(result.stored.replies.sole, REPORT)
    assert_includes result.answer, "referencia quedó registrada como inaccesible"
    assert_includes result.answer, ALTERNATIVE
    assert_includes result.spoken, ALTERNATIVE
    assert_not_includes result.answer, QUESTION
  end

  test "asking again for an unavailable reference does not install it or close the case" do
    result = replay(alternative: QUESTION)

    assert_nil result.apply_error
    assert_equal :none, result.next_step.action
    assert_equal "unavailable_question", result.next_step.reason
    assert_nil result.next_step.line
    assert_nil result.stored.pending_question
    assert_equal "unknown", Rag::AnswerContract.part_state(result.stored, "p1")
    assert_not_includes result.answer, QUESTION
  end

  test "an unavailable safety result stays required even if the tool proposes a diagnostic alternative" do
    result = replay(alternative: ALTERNATIVE, blocked: true, purpose: "safety")

    assert_nil result.apply_error
    assert_equal "unknown", Rag::AnswerContract.part_state(result.stored, "p1")
    assert_empty result.episode.answer_report.fetch("next_questions", {})
    assert_empty result.episode.answer_report.fetch("intervention_blocked_by", [])
    assert_equal :repeat, result.next_step.action
    assert_equal QUESTION, result.stored.pending_question.fetch("question")
    assert_equal "safety", result.stored.pending_question.fetch("purpose")
    assert_not_includes result.answer, ALTERNATIVE
  end

  private

  def replay(alternative:, blocked: false, purpose: "diagnostic")
    episode = FieldUnavailableReplay.initial_episode(purpose:)
    old_cid = episode.pending_question.fetch("asked_cid")
    turn = {
      "message" => REPORT, "correlation_id" => FieldCases::Payload.correlation_for("text"), "episode_before" => episode.to_h,
      "sources" => [], "draft" => "La comprobación quedó registrada.\n\n" +
        %(<seguimiento accion="nueva" finalidad="diagnostico" origen="terreno">#{QUESTION}</seguimiento>)
    }
    raw = FieldUnavailableReplay.unavailable_payload(episode, alternative:, blocked:)
    replay_turn(turn, raw:, history: [ { "message" => "Estoy revisando el registro.", "published" => QUESTION, "correlation_id" => old_cid } ])
  end
end
