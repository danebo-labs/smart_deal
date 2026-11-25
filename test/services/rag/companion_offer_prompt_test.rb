# frozen_string_literal: true

require "test_helper"

class Rag::CompanionOfferPromptTest < ActiveSupport::TestCase
  test "the opening contextual user message offers only a new question" do
    prompt = prepare
    assert_includes prompt.user, '<seguimiento accion="nueva"'
    assert_not_includes prompt.user, "aplaza="
    assert_not_includes prompt.user, 'accion="repetir"'
    assert_includes prompt.user, "si no corresponde ninguna, no escribas la etiqueta"
  end

  test "a diagnostic check offers repeat and a new question with the actual reference" do
    prompt = prepare(purpose: "diagnostic")
    assert_includes prompt.user, '<seguimiento accion="repetir"'
    assert_match(/<seguimiento accion="nueva"[^>]*aplaza="q1.p1"/, prompt.user)
  end

  test "a safety check only offers repeat" do
    prompt = prepare(purpose: "safety")
    assert_includes prompt.user, '<seguimiento accion="repetir"'
    assert_not_includes prompt.user, 'accion="nueva"'
    assert_not_includes prompt.user, "aplaza="
  end

  test "the contextual system message carries no all-purpose template" do
    prompt = prepare
    assert_not_includes prompt.system, 'aplaza="qN.pN"'
    assert_not_includes prompt.system, "<seguimiento "
  end

  private

  def prepare(purpose: nil)
    with_check_outcome_flag("true") do
      episode = Rag::ActiveEpisode.open(correlation_id: "query:initial", now: Time.current)
      if purpose
        episode.pending_question = { "type" => "documented_context", "question" => "¿Qué estado muestra AX1?",
          "targets" => [], "purpose" => purpose, "asked_cid" => "query:initial" }
        Rag::AnswerContract.stamp!(episode)
      end
      session = FieldCases::TurnContext.new(active_episode: episode.to_h, conversation_history: [])
      Rag::CompanionDirectAnswer.prepare(raw_question: "AX1 vibró.", chunks: [], episode: episode,
        session: session, correlation_id: "query:trial")
    end
  end
end
