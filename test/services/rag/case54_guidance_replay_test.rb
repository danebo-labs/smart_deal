# frozen_string_literal: true

require "test_helper"
require_relative "../../support/case_capture_replay"

class Rag::Case54GuidanceReplayTest < ActiveSupport::TestCase
  include CaseCaptureReplay

  TURNS = CaseCaptureReplay.load_capture("otis_case54_20261203.json").fetch("turns")

  test "the draft with an unsupported recommendation falls back to the previous question" do
    result = replay(3)

    assert_equal "term_not_in_source", result.next_step.reason
    assert result.next_step.repeat?
    assert_includes result.answer, "Cuando lo hagas"
    assert_equal TURNS[2].fetch("published"), result.answer
    assert_equal TURNS[2].fetch("spoken"), result.spoken
  end

  test "the captured close includes the verified symptom and event outcome in speech" do
    result = replay(4)

    assert result.next_step.closes?
    assert_nil result.stored.pending_question
    assert_includes result.answer, "no apareció S03 nuevo"
    assert_includes result.spoken, "el SDI se mantuvo estable"
    assert_includes result.spoken, "no apareció S03 nuevo"
    assert_not_includes result.spoken, "Antes de la intervención"
    assert_not_includes result.answer, "en ambos viajes» y «el SDI se mantuvo estable"
  end

  test "an initial report can publish and speak a supported first check without waiting for a question" do
    turn = TURNS.first
    episode = Rag::ActiveEpisode.open(correlation_id: turn.fetch("correlation_id"), now: Time.iso8601("2026-12-03T07:58:22-03:00"))
    question = "¿Qué encontraste en el cableado del encoder de rescate?"
    draft = <<~TEXT
      Comprobación: La fuente indica «Comprobar el cableado del encoder de rescate» [8].

      <seguimiento accion="nueva" finalidad="diagnostico" motivo_pregunta="Distingue una conexión defectuosa" origen="terreno">#{question}</seguimiento>
    TEXT

    result = replay(1, from: episode.to_h, draft:)

    assert_nil result.apply_error
    assert_equal question, result.stored.pending_question.fetch("question")
    assert_includes result.answer, "Comprobar el cableado del encoder de rescate"
    assert_includes result.spoken, "Comprobar el cableado del encoder de rescate"
    assert result.spoken.end_with?(question)
  end

  test "the new fault focuses the follow-up on the configuration evidence" do
    turn = TURNS[1]
    question = "¿Tienes un registro de cómo estaban conectados los canales cuando funcionaba correctamente?"
    raw = turn.fetch("interpreter_raw").deep_dup
    raw["replies"].first.merge!("missing" => [ "Asignación de referencia para contrastar el cableado" ],
      "next_question" => question)

    result = replay(2, raw:)

    assert_nil result.apply_error
    assert_equal "S03", result.stored.fact("fault_code").fetch("value")
    assert_equal question, result.stored.pending_question.fetch("question")
    assert result.answer.end_with?(question)
    assert result.spoken.end_with?(question)
    assert_not_includes result.answer, TURNS[1].dig("followup", "question")
  end

  test "a reported reading without a reference asks for the datum that would select the intervention" do
    question = "¿Tienes un plano o registro del equipo que indique la asignación esperada de los canales?"
    raw = retire_check(3, question:)
    draft = <<~TEXT
      La lectura actual permite comparar el cableado con la asignación del equipo. Esa comparación permite decidir si corresponde restituir los cables.

      <seguimiento accion="repetir"></seguimiento>
    TEXT

    result = replay(3, raw:, draft:)

    assert_nil result.apply_error
    assert_equal :new, result.next_step.action
    assert_equal "obsolete", Rag::AnswerContract.part_state(result.stored, "p2")
    assert_equal question, result.stored.pending_question.fetch("question")
    assert_includes result.answer, question
    assert result.spoken.end_with?(question)
    assert_not_includes result.answer, "cambiar SDI-DIR de 0 a 1"
    assert_not_includes result.spoken, TURNS[1].dig("followup", "question")
  end

  test "a report with the missing reference and restriction can recommend and verify without being asked" do
    message = "El registro de la última operación correcta muestra A en P7.4 y B en P7.5, al revés de lo que medí hoy. Necesito conservar el SDI-DIR en 0."
    question = "Si aplicas la corrección, ¿cómo se comporta el SDI durante los viajes controlados y aparece un S03 nuevo en el registro?"
    raw = retire_check(3).merge("observations" => [ 0, 1 ], "checks" => [])
    draft = <<~TEXT
      Recomendación: Restituye A a P7.4 y B a P7.5 y conserva SDI-DIR en 0 para recuperar la asignación registrada.
      La fila S03 indica «intercambiar entre sí los cables, en el conector P7.4 por el P7.5 de la SPBC_III» [9].
      Haz la intervención según el procedimiento autorizado de tu empresa.

      <seguimiento accion="nueva" finalidad="diagnostico" motivo_pregunta="Comprueba si la corrección cambió el síntoma" origen="terreno">#{question}</seguimiento>
    TEXT

    result = replay(3, message:, raw:, draft:)

    assert_nil result.apply_error
    assert_equal question, result.stored.pending_question.fetch("question")
    assert_includes result.answer, "Restituye A a P7.4 y B a P7.5"
    assert_includes result.spoken, "Restituye A a P7.4 y B a P7.5"
    assert_includes result.spoken, "procedimiento autorizado"
    assert result.spoken.end_with?(question)
  end

  private

  def retire_check(number, question: nil)
    turn = TURNS.fetch(number - 1)
    part = turn.dig("episode_before", "pending_question", "parts", 0, "id")
    reply = { "part_id" => part, "state" => "obsolete", "spans" => [ 0 ], "missing" => [],
      "reason" => "La lectura de este turno orienta una decisión distinta." }
    reply["next_question"] = question if question
    turn.fetch("interpreter_raw").merge("replies" => [ reply ])
  end

  def replay(number, **overrides)
    replay_turn(TURNS.fetch(number - 1), history: TURNS.first(number - 1), **overrides)
  end
end
