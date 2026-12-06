# frozen_string_literal: true

require "test_helper"
require_relative "../../support/case_capture_replay"

class Rag::Case62LiveReplayTest < ActiveSupport::TestCase
  include CaseCaptureReplay

  CAPTURE = CaseCaptureReplay.load_capture("otis_case62_live_20261204.json")
  TURNS = CAPTURE.fetch("turns")
  RESULTS = [ "LRD quedó inactiva", "la fotocélula provocó la reapertura", "cerró por completo", "DFC se mantuvo activo", "no apareció otro 0102" ].freeze

  test "the admitted photo and both short manual definitions survive publication and speech" do
    photo = TURNS.first
    observed = photo.fetch("photo_observation")
    sources = photo.fetch("sources").first(2).zip(%w[cor cr]).map do |row, label|
      { "content" => row.fetch("row"), "applicability" => "compatible", "companion_table" => [ label ] }
    end
    text = 'En la pantalla se leen "COR" y "CR" [F].' + "\n\n" +
      "COR es el modo «Viaje de Corrección» [1]. CR es el estado de movimiento «Viaje de Corrección» [2]."
    episode = episode_from(TURNS.second.fetch("episode_before"))
    backed = Rag::CompanionClaimBacking.call(text: text, sources: sources, technician_texts: [], episode: episode,
      admitted_observation: observed)
    assert_empty backed.removed
    assert_includes backed.text, '"CR"'
    session = FieldCases::TurnContext.new(active_episode: episode.to_h, conversation_history: [])
    spoken = travel_to(Time.iso8601(episode.updated_at)) do
      FieldCases::SpokenAnswer.call(photo.fetch("published"), session: session, correlation_id: photo.fetch("correlation_id"), locale: :es)
    end
    assert_includes spoken, "COR indica Viaje de Corrección"
    assert_includes spoken, "CR indica Viaje de Corrección"
    assert_includes spoken, episode.pending_question.fetch("question")
  end

  test "a repeated console label from an uncertain photo remains a reading unless the report identifies a fault" do
    photo = TURNS.first
    episode = episode_from(TURNS.second.fetch("episode_before"))
    context = Rag::ActivePhotoContext.from_observation(field_photo_id: 1, observation: photo.fetch("photo_observation"),
      correlation_id: photo.fetch("correlation_id"))
    message = CAPTURE.fetch("opening_repeated_labels")
    raw = { "move" => "report", "identities" => [ { "span" => "CR", "act" => "assert", "slot_hint" => "fault_code" } ] }
    rejected = Rag::NumberedPerception.new(raw, spans: Rag::TurnSpans.new(message), episode: episode, turn: message,
      explicit_case: true, photo_context: context)
    assert_equal [ "mention", nil ], rejected.payload.fetch("assertions").sole.values_at("act", "slot_hint")
    assert_equal "GECB", episode.fact("controller").fetch("value")

    confirmed = "El historial de ese intento registra CR como código de avería."
    raw.fetch("identities").first["fault_evidence_span"] = 0
    accepted = Rag::NumberedPerception.new(raw, spans: Rag::TurnSpans.new(confirmed), episode: episode, turn: confirmed,
      explicit_case: true, photo_context: context)
    assert_equal [ "assert", "fault_code" ], accepted.payload.fetch("assertions").sole.values_at("act", "slot_hint")
  end

  test "the current event and readings lead to the observed mechanism and a recommendation once the obstruction is known" do
    checked = replay_turn(TURNS.fetch(1), history: TURNS.first(1))
    assert_nil checked.apply_error
    assert_equal "0102 OpMode DTC", checked.stored.fact("fault_code").fetch("value")
    assert_includes checked.stored.observations.pluck("text").join(" "), "LRD ya estaba activa y DOS seguía inactiva"
    assert_includes checked.next_step.line, "fotocélula"
    assert_includes checked.spoken, checked.next_step.line

    recommended = replay_turn(TURNS.fetch(2), history: TURNS.first(2), from: checked.stored.to_h)
    assert_nil recommended.apply_error
    assert_equal :new, recommended.next_step.action
    [ recommended.answer, recommended.spoken ].each do |text|
      assert_includes text.downcase, "retirar la cinta"
      assert_includes text, "prueba de protección distinta"
      assert_includes text, recommended.next_step.line
    end
  end

  test "a bundled draft after a settled diagnosis publishes one grounded field question" do
    turn = TURNS.fetch(1)
    body = turn.fetch("draft").split("<seguimiento", 2).first.rstrip
    draft = [ body, CAPTURE.fetch("bundled_followup") ].join("\n\n")
    result = replay_turn(turn, history: TURNS.first(1), draft: draft)

    assert_nil result.apply_error
    assert_equal :new, result.next_step.action
    question = "¿Qué observaste en la fotocélula del piso 3 durante el cierre?"
    assert_equal question, result.stored.pending_question.fetch("question")
    assert_includes result.answer, question
    assert_includes result.spoken, question
    assert_not_includes result.answer, "¿Había algo en el vano"
  end

  test "the Otis replay closes when the technician describes the protection and normal tests separately" do
    turn = TURNS.last
    correction = "Quité la cinta."
    reading = "Con el haz libre LRD quedó inactiva."
    protection = "Hice la prueba de protección de la fotocélula."
    reopened = "En esa prueba la puerta volvió a abrir como corresponde."
    normal = "Después hice un cierre normal, en una maniobra aparte."
    closed = "En ese cierre la puerta cerró por completo, DFC se mantuvo activo y no apareció otro 0102."
    message = [ correction, reading, protection, reopened, normal, closed ].join(" ")
    spans = Rag::TurnSpans.new(message).to_prompt.index_by { |span| span.fetch("text") }
    indices = spans.transform_values { |span| span.fetch("index") }
    raw = turn.fetch("interpreter_raw").deep_dup.merge(
      "observations" => indices.values_at(correction, reading, reopened, closed),
      "checks" => [
        { "span" => indices.fetch(protection), "status" => "done", "result_span" => indices.fetch(reopened) },
        { "span" => indices.fetch(normal), "status" => "done", "result_span" => indices.fetch(closed) }
      ],
      "replies" => [
        { "part_id" => "p3", "state" => "complete", "spans" => [ indices.fetch(closed) ], "missing" => [] }
      ],
      "symptom" => {
        "status" => "cleared_in_test", "symptom_span" => indices.fetch(closed), "test_span" => indices.fetch(normal),
        "outcomes" => indices.values_at(reading, reopened, closed), "trial_complete" => true
      }
    )

    result = replay_turn(turn, history: TURNS.first(3), message: message, raw: raw)

    assert_nil result.apply_error
    assert result.next_step.closes?
    assert_nil result.stored.pending_question
    [ result.answer, result.spoken ].each do |text|
      assert_includes text, "volvió a abrir"
      assert_includes text, "cerró por completo"
      assert_includes text, "DFC se mantuvo activo"
      assert_includes text, "no apareció otro 0102"
      assert_not_includes text, "¿"
    end
  end

  test "the captured normal and protection tests close and keep each reported result in storage web and speech" do
    turn = TURNS.last
    [ turn.fetch("interpreter_raw"), CAPTURE.fetch("shared_report_interpreter_raw") ].each do |raw|
      result = replay_turn(turn, history: TURNS.first(3), raw: raw)
      assert result.perception.diagnosis.trial_complete?, [ raw.fetch("symptom"), result.perception.diagnosis.status ].inspect
      assert_nil result.apply_error
      assert result.next_step.closes?
      assert_nil result.stored.pending_question
      stored = (result.stored.observations.pluck("text") + result.stored.checks.pluck("result")).compact.join(" ")
      [ result.answer, result.spoken, stored ].each do |text|
        RESULTS.each { |reading| assert_includes text, reading }
        assert_not_includes text, "¿"
      end
      assert_includes result.spoken, "condiciones de la prueba reportada"
    end
  end
end
