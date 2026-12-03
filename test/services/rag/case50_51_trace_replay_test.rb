# frozen_string_literal: true

require "test_helper"
require_relative "../../support/case_capture_replay"

# Captures: test/fixtures/files/field_companion/otis_case50_51_20261202.json
# Real entries: message, episode_before, interpreter_raw, draft, sources, published, spoken.
# Simulated: repaired interpreter outputs where noted; SpokenAnswer is deterministic (no TTS).
class Rag::Case5051TraceReplayTest < ActiveSupport::TestCase
  include CaseCaptureReplay

  CAPTURE = CaseCaptureReplay.load_capture("otis_case50_51_20261202.json")
  CASE51 = CAPTURE.fetch("cases").fetch("51").fetch("turns")
  CASE50 = CAPTURE.fetch("cases").fetch("50").fetch("turns")
  POST_TEST = "Después de la corrección, ¿el SDI dejó de parpadear en un viaje controlado, el LED 3 de DOWN se apagó, o reapareció el parpadeo y se registró un S03 nuevo?"
  LED_UNOBSERVED = "No observe el LED 3 de down."

  test "285 advances from the wiring check to the post-correction test on screen and in speech" do
    # Real capture: interpreter settled the wiring check; draft asked the post-test without <seguimiento>.
    turn = CASE51.fetch("285")
    replay = replay_turn(turn, history: history_before(CASE51, 285))

    assert_equal "complete", Rag::AnswerContract.part_state(replay.episode, "p1")
    assert_equal :new, replay.next_step.action
    assert_equal POST_TEST, replay.next_step.line
    assert_includes replay.answer, "restaurar la posición de los canales del registro"
    assert_includes replay.answer, POST_TEST
    assert_not_includes replay.answer, "¿Qué encontraste al revisar el cableado"
    assert_match(/restaurar la posición de los canales del registro/i, replay.spoken)
    assert_match(/procedimiento autorizado de tu empresa|verificaciones de seguridad/i, replay.spoken)
    assert_includes replay.spoken, POST_TEST
    assert_not_includes replay.spoken, "¿Qué encontraste al revisar el cableado"
    assert_nil replay.apply_error
    assert_equal POST_TEST, replay.pending.fetch("question")
  end

  test "286 clarification keeps the post-correction test after 285 advances" do
    # Real messages and drafts; episode is the one left by the 285 replay, not the captured q1.
    first = replay_turn(CASE51.fetch("285"), history: history_before(CASE51, 285))
    clarify = CASE51.fetch("286")
    seeded = clarify.merge("episode_before" => first.episode.to_h.merge("updated_at" => clarify.fetch("episode_before").fetch("updated_at")))
    replay = replay_turn(seeded, history: history_before(CASE51, 286) + [ CASE51.fetch("285").merge("published" => first.answer) ])

    assert_equal :repeat, replay.next_step.action
    assert_equal POST_TEST, replay.next_step.line
    assert_includes replay.answer, "intercambiar los cables"
    assert_match(/intercambiar los cables/i, replay.spoken)
    assert_includes replay.spoken, POST_TEST
    assert_not_includes replay.spoken, "¿Qué encontraste al revisar el cableado"
    assert_not_includes replay.spoken, "Danebo aplazó"
  end

  test "287 keeps the unobserved LED and asks only for the functional result" do
    # Real message, draft and episode. The captured tool_input marked the LED check done.
    # Simulated interpreter: not_done, which is what the prompt now requires for a negated
    # dictation. "SDI-Dir se mantuvo estable" does not clear the indicator by itself.
    turn = CASE51.fetch("287")
    raw = turn.fetch("interpreter_raw").deep_dup
    led = raw.fetch("checks").find { |check| check["span"] == 4 }
    led["status"] = "not_done"
    replay = replay_turn(turn, history: history_before(CASE51, 287), raw: raw)

    assert_equal "not_done", replay.episode.checks.find { |row| row["subject"].include?("LED") }&.dig("status")
    assert_includes replay.answer, "S03"
    assert_includes replay.answer, "dejó de parpadear"
    assert_not_includes replay.answer, "¿Qué encontraste al revisar el cableado"
    assert_not_includes replay.spoken, "Danebo aplazó"
    assert_includes replay.spoken, "dejó de parpadear"
    assert_operator replay.spoken.scan(/LED/i).length, :<=, 1
  end

  test "280 completes the identification when current and recorded positions are reported" do
    # Real message and draft. Simulated interpreter: complete (not partial) — the
    # captured model left causation as a missing outcome of the identification.
    turn = CASE50.fetch("280")
    raw = turn.fetch("interpreter_raw").merge(
      "replies" => [ { "part_id" => "p4", "state" => "complete", "spans" => [ 2, 3, 4, 5 ], "missing" => [] } ]
    )
    draft = <<~TEXT
      Hoy A está en P7.5 y B en P7.4. El registro dice A en P7.4 y B en P7.5, con SDI-DIR en 0.

      El manual documenta para S03 «intercambiar entre sí los cables, en el conector P7.4 por el P7.5 de la SPBC_III» [11].

      Recomendación: restablecer A en P7.4 y B en P7.5, y mantener SDI-DIR en 0.

      Después del cambio, ¿el SDI dejó de parpadear en subida y en bajada, y apareció un S03 nuevo?
    TEXT
    replay = replay_turn(turn, history: history_before(CASE50, 280), raw: raw, draft: draft)

    assert_equal "complete", Rag::AnswerContract.part_state(replay.episode, "p4")
    assert_equal :new, replay.next_step.action
    assert_includes replay.next_step.line, "el SDI dejó de parpadear"
    assert_match(/restablecer A en P7\.4/i, replay.spoken)
    assert_includes replay.spoken, "el SDI dejó de parpadear"
    assert_not_includes replay.answer, "¿Los canales A y B del encoder de rescate están intercambiados?"
  end

  test "281 publishes technician facts after a dispensable quote is dropped by the guard" do
    # Real capture: AnswerSafety removed the sentence with the S03 cause quote.
    turn = CASE50.fetch("281")
    replay = replay_turn(turn, history: history_before(CASE50, 281))

    assert replay.result.dig(:companion_publication, "accepted"), replay.result.fetch(:companion_publication).inspect
    assert_not_includes replay.answer, "No pude preparar una orientación fiable"
    assert_match(/P7\.[45]|SDI-DIR|viaje controlado/i, replay.answer)
  end

  test "282 keeps the technician result when the channel-fault sentence loses its quote" do
    # Real capture. The draft cites the S03 row and then a channel-fault sentence the guard drops.
    turn = CASE50.fetch("282")
    replay = replay_turn(turn, history: history_before(CASE50, 282))

    assert replay.result.dig(:companion_publication, "accepted"), replay.result.fetch(:companion_publication).inspect
    assert_match(/SDI estable|no muestra S03|S03 nuevo/i, replay.answer)
    assert_not_includes replay.answer, "No pude preparar una orientación fiable"
  end

  test "stable indicator, no new code, and unobserved LED close and keep the auxiliary check" do
    # Simulated interpreter on a fresh contract episode. Clear indicator wording.
    # The negated LED reading is not_done, as the prompt requires; Ruby does not reclassify it.
    cid = "query:close-led"
    message = "Hice un viaje controlado en subida y otro en bajada. El SDI se mantuvo estable en ambos viajes. " \
      "Revisé el registro al terminar y no apareció ningún S03 nuevo. #{LED_UNOBSERVED}"
    question = "¿El SDI dejó de parpadear en ambas direcciones y apareció un S03 nuevo?"
    episode = contract_episode(cid, question, purpose: "diagnostic")
    turn = {
      "correlation_id" => cid, "message" => message, "episode_before" => episode.to_h,
      "draft" => "Resultado: El SDI se mantuvo estable en ambos viajes. No apareció ningún S03 nuevo.\n\n" \
        "La fuente indica que ese mensaje se restablece con «Un viaje controlado desde la TCBC / GECB con las señales del encoder cambiadas» [8].\n\n" \
        "Sin verificar: El LED 3 de DOWN quedó sin verificar.\n\n<seguimiento accion=\"cerrar\"></seguimiento>",
      "sources" => CASE51.fetch("287").fetch("sources"),
      "interpreter_raw" => {
        "move" => "answer_pending", "observations" => [ 1, 2, 3 ], "clarification_target" => nil,
        "new_work_evidence" => -1, "checks" => [ { "span" => 3, "status" => "not_done", "result_span" => 3 } ],
        "identities" => [], "replies" => [ { "part_id" => "p1", "state" => "complete", "spans" => [ 1, 2 ], "missing" => [] } ],
        "symptom" => { "status" => "cleared_in_test", "symptom_span" => 1, "test_span" => 0 },
        "search" => [ "SDI", "S03" ], "settled_checks" => []
      }
    }
    replay = replay_turn(turn, history: [], message: message)

    assert_equal "not_done", replay.episode.checks.find { |row| row["subject"] == LED_UNOBSERVED }&.dig("status")
    assert_equal :close, replay.next_step.action
    assert_nil replay.apply_error
    assert_nil replay.pending
    assert_includes replay.answer, "El SDI se mantuvo estable"
    assert_includes replay.answer, "No apareció ningún S03 nuevo"
    assert_includes replay.spoken, "El SDI se mantuvo estable"
    assert_match(/LED 3/i, replay.spoken)
    assert_operator replay.spoken.scan(/LED 3/i).length, :<=, 1
    assert_not_includes replay.spoken, "Danebo aplazó"
    assert_includes replay.stored.checks.pluck("subject"), LED_UNOBSERVED
  end

  test "missing register reading keeps prior results and asks only for the needed datum" do
    cid = "query:missing-register"
    message = "El SDI se mantuvo estable en ambos viajes. Todavía no revisé el registro. #{LED_UNOBSERVED}"
    question = "¿El SDI dejó de parpadear y apareció un S03 nuevo?"
    episode = contract_episode(cid, question, purpose: "diagnostic")
    turn = {
      "correlation_id" => cid, "message" => message, "episode_before" => episode.to_h,
      "draft" => "El SDI se mantuvo estable.\n\n¿Apareció un S03 nuevo en el registro al terminar los viajes?",
      "sources" => CASE51.fetch("287").fetch("sources"),
      "interpreter_raw" => {
        "move" => "answer_pending", "observations" => [ 0 ], "clarification_target" => nil,
        "new_work_evidence" => -1, "checks" => [ { "span" => 2, "status" => "not_done", "result_span" => -1 } ],
        "identities" => [],
        "replies" => [ { "part_id" => "p1", "state" => "partial", "spans" => [ 0 ], "missing" => [ "resultado del registro" ] } ],
        "symptom" => { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 },
        "search" => [], "settled_checks" => []
      }
    }
    replay = replay_turn(turn, history: [], message: message)

    assert_equal "partial", Rag::AnswerContract.part_state(replay.episode, "p1")
    assert_includes replay.answer, "S03 nuevo"
    assert_equal "not_done", replay.episode.checks.find { |row| row["subject"] == LED_UNOBSERVED }&.dig("status")
  end

  test "a pending safety check is not closed by a cleared diagnostic result" do
    cid = "query:safety-open"
    question = "¿Confirmó el bloqueo de energía antes de tocar el cableado?"
    episode = contract_episode(cid, question, purpose: "safety")
    message = "Hice la prueba. El SDI se mantuvo estable. No apareció S03 nuevo."
    turn = {
      "correlation_id" => cid, "message" => message, "episode_before" => episode.to_h,
      "draft" => "Resultado: El SDI se mantuvo estable.\n\n<seguimiento accion=\"cerrar\"></seguimiento>",
      "sources" => CASE51.fetch("287").fetch("sources"),
      "interpreter_raw" => {
        "move" => "report", "observations" => [ 1, 2 ], "clarification_target" => nil,
        "new_work_evidence" => -1, "checks" => [], "identities" => [], "replies" => [],
        "symptom" => { "status" => "cleared_in_test", "symptom_span" => 1, "test_span" => 0 },
        "search" => [], "settled_checks" => []
      }
    }
    replay = replay_turn(turn, history: [], message: message)

    assert_equal :repeat, replay.next_step.action
    assert_equal "safety", replay.pending.fetch("purpose")
    assert_includes replay.next_step.line, "bloqueo de energía"
  end

  test "283 speech reads the initial action and its safety condition" do
    turn = CASE51.fetch("283")
    context = FieldCases::TurnContext.new(active_episode: turn.fetch("checkpoint"), conversation_history: [])
    speech = travel_to(Time.iso8601(turn.dig("checkpoint", "updated_at"))) do
      FieldCases::SpokenAnswer.call(turn.fetch("published"), session: context,
        correlation_id: turn.fetch("correlation_id"), locale: :es)
    end

    assert_match(/revisa ese cableado|verificaciones de seguridad/i, speech)
    assert_includes speech, "¿Qué encontraste al revisar el cableado del encoder de rescate"
  end

  private

  def history_before(turns, number)
    turns.select { |key, _| key.to_i < number }.sort_by { |key, _| key.to_i }.map(&:last)
  end

  def contract_episode(correlation_id, question, purpose:)
    now = Time.current
    episode = Rag::ActiveEpisode.open(correlation_id: correlation_id, now: now, contract: Rag::AnswerContract::VERSION)
    episode.pending_question = Rag::PendingQuestion.from_publication(question).merge(
      "purpose" => purpose, "asked_cid" => correlation_id
    )
    Rag::AnswerContract.stamp!(episode)
    episode.to_h.merge("updated_at" => now.iso8601)
  end
end
