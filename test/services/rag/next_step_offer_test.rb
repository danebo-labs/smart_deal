# frozen_string_literal: true

require "test_helper"

class Rag::NextStepOfferTest < ActiveSupport::TestCase
  TURN = "AX1 vibró. Terminó la maniobra. Cesó el ruido."
  QUESTION = "¿Qué estado muestra AX1?"
  ACTIONS = {
    repeat: [ 'accion="repetir"', :repeat ],
    new: [ 'accion="nueva" origen="terreno"', :new ],
    defer: [ 'accion="nueva" origen="terreno" aplaza="q1.p1" evidencia="1" motivo="Orienta la comprobación."', :new ],
    close: [ 'accion="cerrar"', :close ]
  }.freeze

  test "the offer and validation agree across required checks and closure" do
    states = [
      [ nil, nil, %w[nueva], nil, { repeat: "no_open_check", defer: "no_open_check", close: "closure_not_supported" } ],
      [ "diagnostic", nil, %w[repetir nueva], "q1.p1", { new: "pending_check_unresolved", close: "closure_not_supported" } ],
      [ "safety", nil, %w[repetir], nil, { new: "pending_check_unresolved", defer: "cannot_defer_check", close: "closure_not_supported" } ],
      [ "multiple", nil, %w[repetir], nil, { new: "pending_check_unresolved", defer: "pending_check_unresolved", close: "closure_not_supported" } ],
      [ nil, cleared, %w[nueva cerrar], nil, { repeat: "no_open_check", defer: "no_open_check" } ],
      [ nil, nil, %w[repetir nueva], nil, { defer: "no_open_check", close: "closure_not_supported" }, previous_outcome ]
    ]

    states.each do |purpose, diagnosis, actions, reference, reasons, outcome|
      episode = episode_for(purpose)
      offer = Rag::NextStep.offer(episode: episode, outcome: outcome, diagnosis: diagnosis)
      assert_equal actions, offer.fetch(:actions), [ purpose, diagnosis&.status, outcome&.required ].inspect
      assert_equal reference, offer[:defer] if reference
      assert_nil offer[:defer] unless reference

      ACTIONS.each do |key, (attributes, accepted_action)|
        question = QUESTION unless key == :close
        field = Rag::FollowupQuestion.extract("<seguimiento #{attributes}>#{question}</seguimiento>")
        decision = Rag::NextStep.new(episode: episode, outcome: outcome, diagnosis: diagnosis, sources: [],
          technician_texts: [ TURN ], photo_context: nil, correlation_id: "query:result", locale: :es).call(field)
        if reasons.key?(key)
          assert_equal reasons.fetch(key), decision.reason, [ purpose, key ].inspect
        else
          assert_nil decision.reason, [ purpose, key ].inspect
          assert_equal accepted_action, decision.action
        end
      end
    end
  end

  test "independent trial evidence prevents an unbound repeat while safety remains required" do
    [ [ "diagnostic", :hold ], [ "safety", :repeat ] ].each do |purpose, action|
      episode = episode_for(purpose)
      # The symptom and completed cycle are anchored in a separately stored check.
      episode.upsert_check!({ subject: "Terminó la maniobra.", status: "done", result: "Cesó el ruido." },
        correlation_id: "query:result")
      session = FieldCases::TurnContext.new(active_episode: episode.to_h, conversation_history: [])
      outcome = Rag::CheckOutcome.new(episode: episode, session: session, correlation_id: "query:result", pending_reply_unbound: true)
      step = Rag::NextStep.new(episode: episode, outcome: outcome, diagnosis: cleared, sources: [],
        technician_texts: [ TURN ], photo_context: nil, correlation_id: "query:result", locale: :es)
      decision = step.call(nil)

      assert_equal action, decision.action
      assert_not decision.closes?
      assert_nil Rag::ActiveEpisodeTurn.apply_next_step!(episode, decision, "query:result")
      if purpose == "safety"
        assert_equal purpose, episode.pending_question.fetch("purpose")
      else
        assert_nil episode.pending_question
        assert_equal "deferred", episode.replies.sole.fetch("state")
      end
    end
  end

  private

  def episode_for(purpose)
    episode = Rag::ActiveEpisode.open(correlation_id: "query:open", now: Time.current)
    if purpose
      question = "¿Qué se oyó junto a AX1?"
      episode.pending_question = { "type" => "documented_context", "question" => question, "targets" => [],
        "purpose" => (purpose == "multiple" ? "diagnostic" : purpose), "asked_cid" => "query:asked" }
      episode.pending_question["shown"] = { "question" => "¿Qué se vio junto a BX2?" } if purpose == "multiple"
      Rag::AnswerContract.stamp!(episode)
      episode.append_observation!("AX1 vibró", correlation_id: "query:result")
    end
    episode
  end

  def cleared
    Rag::DiagnosticTurn.new("cleared_in_test", "Cesó el ruido.", "Terminó la maniobra.", nil, nil, indexed: true)
  end

  def previous_outcome
    episode = episode_for("diagnostic")
    session = FieldCases::TurnContext.new(active_episode: episode.to_h, conversation_history: [])
    Rag::CheckOutcome.new(episode: episode, session: session, correlation_id: "query:result")
  end
end
