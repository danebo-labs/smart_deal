# frozen_string_literal: true

require "test_helper"
require_relative "../../support/case_capture_replay"
require_relative "../../support/field_case_history_helper"

class Rag::Case52TraceReplayTest < ActiveSupport::TestCase
  include CaseCaptureReplay
  include FieldCaseHistoryHelper

  CAPTURE = CaseCaptureReplay.load_capture("otis_case52_20261202.json")
  TURNS = CAPTURE.fetch("turns")
  TIMING = "¿La prueba que reportaste fue antes o después de aplicar la corrección?"
  RESULT = "SDI se mantuvo estable en ambos viajes. No apareció ningún S03 nuevo."

  test "turn 2 stores the new code and LED report and follows the new evidence" do
    result = replay(2)

    assert_nil result.apply_error
    assert_equal "S03", result.stored.fact("fault_code").fetch("value")
    assert_includes result.stored.observations.pluck("text"), "quedo encendido el LED 3 de down"
    deferral = result.stored.replies.find { |row| row["state"] == "deferred" }
    assert_equal "p1", deferral.fetch("p")
    assert_equal "Después de un viaje  del SDI aparecion un S03 nuevo",
      TURNS[1].fetch("message")[deferral.fetch("a")...deferral.fetch("b")]

    question = TURNS[1].dig("followup", "question")
    assert_equal :new, result.next_step.action
    assert_equal question, result.stored.pending_question.fetch("question")
    assert_current_question result, question
    assert_not_includes result.answer, TURNS[0].dig("followup", "question")
    assert_not_includes result.spoken, TURNS[0].dig("followup", "question")
  end

  test "deferral evidence uses the admitted text with folded vowels and preserves ñ" do
    original = TURNS[1]
    draft = original.fetch("draft").sub('evidencia="2"', 'evidencia="1"')
    [ [ "SEÑAL", "señal", true ], [ "SENAL", "señal", false ], [ "CÓDIGO", "codigo", true ] ].each do |written, selected, matches|
      turn = original.merge("message" => "Apareció #{written}  en el registro.")
      episode = episode_from(turn.fetch("episode_before"))
      episode.observations << { "correlation_id" => turn.fetch("correlation_id"), "text" => "Apareció #{selected} en el registro." }
      next_step = Rag::NextStep.new(episode: episode, outcome: nil, diagnosis: nil, sources: [],
        technician_texts: [ turn.fetch("message") ], photo_context: nil, correlation_id: turn.fetch("correlation_id"), locale: :es)
      field = Rag::FollowupQuestion.extract(draft)

      decision = next_step.call(field)
      if matches
        assert_equal :new, decision.action
        assert_equal turn.fetch("message"), turn.fetch("message")[decision.deferral.fetch("a")...decision.deferral.fetch("b")]
      else
        assert_equal :repeat, decision.action
      end
    end
  end

  test "turn 3 records the current wiring and leaves the test open without confirming a cause" do
    result = replay(3)
    assert_nil result.apply_error
    assert_includes result.stored.observations.pluck("text"), "A llega a P7.5 y B llega a P7.4."
    assert_includes result.stored.observations.pluck("text"), "SDI-DIR sigue en cero."
    assert_includes result.answer, "no puedo confirmar que estén cambiados solo con tu lectura"
    assert_includes result.spoken, "no puedo confirmar que estén cambiados solo con tu lectura"
    assert_equal "diagnostic", result.stored.pending_question.fetch("purpose")
    assert_current_question result, TURNS[2].dig("followup", "question")
  end

  test "a current reading can advance to the functional test after the corrected turn 2" do
    previous = replay(2)
    raw = TURNS[2].fetch("interpreter_raw").deep_dup
    raw["replies"].first.merge!("part_id" => previous.pending.fetch("parts").first.fetch("id"),
      "state" => "partial", "missing" => [ "registro de una operación correcta" ])
    draft = TURNS[2].fetch("draft")
    question = TURNS[2].dig("followup", "question")
    part = previous.pending.fetch("parts").first.fetch("id")
    tag = %(<seguimiento accion="nueva" finalidad="diagnostico" aplaza="#{previous.pending.fetch("id")}.#{part}" motivo="La lectura actual no permite confirmar la causa" origen="terreno" evidencia="2">#{question}</seguimiento>)
    result = replay(3, raw: raw, from: previous.stored.to_h, draft: draft.sub(question, tag))

    assert_nil result.apply_error
    assert_equal :new, result.next_step.action
    assert_includes result.answer, "no puedo confirmar que estén cambiados solo con tu lectura"
    assert_current_question result, question
  end

  test "turn 4 answers the safety detour and leaves the test on screen and in voice" do
    result = replay(4)
    assert_nil result.apply_error
    assert_includes result.answer, "Esto no está en la documentación cargada en este turno"
    assert_includes result.spoken, "Como precaución general"
    assert_equal "diagnostic", result.stored.pending_question.fetch("purpose")
    assert_current_question result, TURNS[3].dig("followup", "question")
  end

  test "turn 5 keeps the outcomes and asks whether the correction preceded the test" do
    result = replay(5, raw: valid_turn5)
    assert_nil result.apply_error
    assert_includes result.stored.checks.pluck("result"), RESULT
    assert_includes result.stored.replies.pluck("state"), "partial"
    assert_equal :new, result.next_step.action
    assert_current_question result, TURNS[4].dig("followup", "question")
  end

  test "turn 6 confirms the previous result and leaves the old LED reading unverified" do
    result = replay(6, raw: turn6("after"))

    assert_nil result.apply_error
    assert_nil result.stored.pending_question
    assert_equal :close, result.next_step.action
    assert_includes result.stored.checks.pluck("result"), RESULT
    verification = result.stored.replies.find { |row| row["verified_cid"] == TURNS[5].fetch("correlation_id") }
    assert_equal TURNS[4].fetch("correlation_id"), verification.fetch("cid")
    assert_equal "complete", verification.fetch("state")
    assert_equal [ "quedo encendido el LED 3 de down" ], verification.fetch("unverified")

    [ result.answer, result.spoken ].each do |text|
      assert_includes text, RESULT
      assert_includes text, "sin verificar"
      assert_includes text, "LED 3 de down"
      assert_not_includes text, "?"
    end
  end

  test "the case stores the verified result, screen text and response spoken" do
    result = replay(6, raw: turn6("after"))
    turn = TURNS[5]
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
        assert_equal result.stored.replies, stored.replies
        assert_nil stored.pending_question
        response = closed.turn.reload.response
        assert_equal result.answer, response.fetch("published_text")
        assert_equal result.spoken, response.fetch("spoken")
      end
    end
  end

  test "an ambiguous correction timeline asks only about timing and stays linked after reload" do
    result = replay(6, raw: turn6("unknown"))
    assert_nil result.apply_error
    assert_includes result.stored.checks.pluck("result"), RESULT
    assert_equal "r2", result.stored.pending_question.fetch("test_reply")
    assert_equal "partial", Rag::AnswerContract.part_state(result.stored, "p4")
    assert_current_question result, TIMING
    [ result.answer, result.spoken ].each do |text|
      assert_includes text, RESULT
      assert_equal 1, text.count("?")
    end

    followup = TURNS[5].merge("message" => "Los viajes fueron después de aplicar la corrección.",
      "correlation_id" => "query:case52-clarified")
    raw = turn6("after")
    raw["replies"].first["spans"] = [ 0 ]
    raw["prior_test"]["unverified"] = []
    resolved = replay_turn(followup, raw: raw, from: result.stored.to_h, history: TURNS)
    assert_nil resolved.apply_error
    assert_equal :close, resolved.next_step.action
    assert_nil resolved.stored.pending_question
  end

  test "a pending safety part cannot be settled by a reference to the diagnostic result" do
    checkpoint = TURNS[5].fetch("episode_before").deep_dup
    question = checkpoint.fetch("pending_question")
    question.merge!("purpose" => "safety", "question" => "¿Se verificó la condición segura de aislamiento?")
    question.fetch("parts").first["text"] = question["question"]
    raw = turn6("after").merge("move" => "report", "replies" => [])
    result = replay(6, raw: raw, from: checkpoint)

    assert_not result.next_step.closes?
    assert_equal "safety", result.stored.pending_question.fetch("purpose")
    assert_not result.stored.replies.any? { |row| row["verified_cid"] }
    assert_current_question result, question["question"]
  end

  test "turn 6 reuses the report persisted by the corrected turn 5" do
    previous = replay(5, raw: valid_turn5)
    raw = turn6("after")
    candidate = Rag::PriorDiagnosticTest.candidate(previous.stored)
    raw["prior_test"]["reply_id"] = candidate.fetch("reply_id")
    result = replay(6, raw: raw, from: previous.stored.to_h)

    assert_nil result.apply_error
    assert_equal :close, result.next_step.action
    assert_nil result.stored.pending_question
    assert_includes result.spoken, RESULT
  end

  test "a claimed prior result cannot close a case with an independent safety check owing" do
    checkpoint = TURNS[5].fetch("episode_before").deep_dup
    checkpoint.fetch("replies") << {
      "id" => "r4", "q" => "q5", "p" => "p5", "state" => "partial", "purpose" => "safety",
      "cid" => TURNS[3].fetch("correlation_id"), "asked_cid" => TURNS[2].fetch("correlation_id")
    }
    checkpoint["id_seq"] = { "q" => 5, "p" => 5, "r" => 4 }
    result = replay(6, raw: turn6("after"), from: checkpoint)

    assert_not result.next_step.closes?
    assert_includes Rag::AnswerContract.required_checks(result.stored).pluck("purpose"), "safety"
    assert_not result.stored.replies.any? { |row| row["verified_cid"] }
  end

  private

  def replay(number, **overrides)
    replay_turn(TURNS.fetch(number - 1), history: TURNS.first(number - 1), **overrides)
  end

  def valid_turn5
    # Both captured attempts exceeded MAX_REPLY_SPANS. Keep the admitted
    # message, checks and draft, and simulate the minimal valid reply.
    TURNS[4].fetch("interpreter_raw").deep_dup.tap do |raw|
      raw["replies"].first["spans"] = [ 2, 17 ]
    end
  end

  def turn6(relation)
    # The captured reply answered the intervention. The additional tool
    # field binds it to the earlier test and identifies any old observation
    # that would only corroborate the primary result.
    TURNS[5].fetch("interpreter_raw").deep_dup.tap do |raw|
      raw["prior_test"] = { "reply_id" => "r2", "relation" => relation, "checks" => [ 2 ],
        "unverified" => (relation == "after" ? [ 2 ] : []) }
      if relation == "unknown"
        raw["replies"].first.merge!("state" => "partial", "missing" => [ "orden de la corrección y la prueba" ])
      end
    end
  end

  def assert_current_question(result, question)
    assert_equal question, result.stored.pending_question.fetch("question")
    assert_equal question, Rag::PendingQuestion.question_in(result.answer, locale: :es)
    assert result.spoken.end_with?(question), result.spoken
  end
end
