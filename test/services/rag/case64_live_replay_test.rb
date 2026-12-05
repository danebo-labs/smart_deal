# frozen_string_literal: true

require "test_helper"
require_relative "../../support/case_capture_replay"

class Rag::Case64LiveReplayTest < ActiveSupport::TestCase
  include CaseCaptureReplay

  TURNS = CaseCaptureReplay.load_capture("otis_case64_live_20261204.json").fetch("turns")
  RESULTS = [ "dos viajes controlados", "la dirección leída coincidió", "el SDI dejó de parpadear", "estaba apagado", "ningún S03 nuevo" ].freeze

  test "the new direction event narrows the inspection to the current routing in the case, screen and speech" do
    result = replay_turn(TURNS.fetch(1), history: TURNS.first(1))

    assert_nil result.apply_error
    observations = result.stored.observations.pluck("text").join(" ")
    assert_includes observations, "apareció un S03 nuevo"
    assert_includes observations, "parpadeo del SDI"
    assert_includes observations, "LED 3 de DOWN"
    assert_equal :new, result.next_step.action
    question = result.stored.pending_question.fetch("question")
    assert_includes question, "llega actualmente cada conductor"
    assert_includes result.answer, question
    assert_includes result.spoken, question
    assert_not_includes result.spoken, "¿qué encontraste"
  end

  test "actual routing and an unavailable history lead to a different reference without telling the technician to intervene" do
    result = replay_turn(TURNS.fetch(2), history: TURNS.first(2))

    assert_nil result.apply_error
    question = result.stored.pending_question.fetch("question")
    assert_includes question, "plano o la documentación de la instalación"
    assert_includes result.stored.observations.pluck("text"), "No tengo registro de cómo estaban conectados cuando el equipo funcionaba bien."
    [ result.answer, result.spoken ].each do |text|
      assert_includes text, question
      assert_not_includes text, "sigue parpadeando"
      assert_not_includes text, "Ejecútala"
    end
  end

  test "the captured post-intervention trial closes without the extra clarification in the conversation" do
    result = replay_turn(TURNS.fetch(3), history: TURNS.first(3))

    assert_nil result.apply_error
    assert result.next_step.closes?
    assert_nil result.stored.pending_question
    [ result.answer, result.spoken ].each do |text|
      RESULTS.each { |reading| assert_includes text, reading }
      assert_not_includes text, "¿"
    end
    stored = (result.stored.observations.pluck("text") + result.stored.checks.pluck("result")).compact.join(" ")
    RESULTS.each { |reading| assert_includes stored, reading }
  end
end
