# frozen_string_literal: true

require "test_helper"

class Rag::NumberedRouteReducerTest < ActiveSupport::TestCase
  READING = "Medí 0 en AX1-53/BX2"

  test "a reading the interpreter left unselected stays in the reloaded state" do
    turn = "La puerta sigue abierta. El indicador marca 0."
    with_check_outcome_flag("true") do
      episode = open_episode
      apply_reading(episode, turn)
      reloaded = Rag::ActiveEpisode.parse(episode.to_h)

      assert episode.observations.any? { |row| row["text"].include?("marca 0") }
      assert reloaded.observations.any? { |row| row["text"].include?("marca 0") }

      asserted = open_episode
      apply_reading(asserted, turn, identity: "marca 0")
      assert Rag::ActiveEpisode.parse(asserted.to_h).observations.any? { |row| row["text"].include?("marca 0") }
    end
  end

  test "flag off keeps only the spans the interpreter selected" do
    with_check_outcome_flag("false") do
      episode = open_episode
      apply_reading(episode, "La puerta sigue abierta. El indicador marca 0.")

      assert episode.observations.none? { |row| row["text"].include?("marca 0") }
    end
  end

  test "a numbered selection keeps only the perception observations" do
    episode = open_episode
    perception = apply_numbered(episode, READING, observations: [ READING ])

    assert perception.indexed?
    assert_equal perception.observations, episode.observations.pluck("text")
    assert_equal [ READING ], episode.observations.pluck("text")
  end

  test "supersedes replaces the selected observation and removes it from Retrieve" do
    episode = open_episode
    prior = "AX1 marcaba 4 V"
    corrected = "BX2 marcaba 4 V"
    apply_numbered(episode, prior, observations: [ prior ])

    perception = apply_numbered(episode, corrected, observations: [ corrected ], supersedes_prior: 0)
    assert_equal [ corrected ], episode.observations.pluck("text")
    decision = Struct.new(:decision).new("retrieve")
    query = Rag::QueryComposer.call(state: episode, turn: corrected, perception: perception, decision: decision)
    assert_includes query, "BX2"
    assert_not_includes query, "AX1"
  end

  test "nominal voltage, an absent code and an indicator write on the legacy route only" do
    nominal_question = { "type" => "documented_context", "question" => "¿Mides +110 Vcc en AX1?", "targets" => [] }
    nominal_turn = "No, 0 V"
    legacy_nominal = open_episode
    legacy_nominal.pending_question = nominal_question
    apply_legacy(legacy_nominal, nominal_turn)
    numbered_nominal = open_episode
    numbered_nominal.pending_question = nominal_question
    apply_numbered(numbered_nominal, nominal_turn)

    assert_includes legacy_nominal.observations.pluck("text"), nominal_turn
    assert_empty numbered_nominal.observations

    absent_turn = "No aparece código de falla en ZX3"
    legacy_absent = open_episode
    apply_legacy(legacy_absent, absent_turn)
    numbered_absent = open_episode
    apply_numbered(numbered_absent, absent_turn, observations: [ absent_turn ])

    assert_equal "absent_confirmed", legacy_absent.fact("fault_code")&.dig("status")
    assert_nil numbered_absent.fact("fault_code")

    indicator_question = { "type" => "documented_context",
      "question" => "¿El LED de AX1 está encendido o apagado: abierto o cerrado?", "targets" => [] }
    legacy_indicator = seeded_indicator(indicator_question)
    apply_legacy(legacy_indicator, "abierto")
    numbered_indicator = seeded_indicator(indicator_question)
    apply_numbered(numbered_indicator, "abierto")

    assert_equal [ "LED de abierto está encendido" ], legacy_indicator.observations.pluck("text")
    assert_equal [ "el LED está encendido" ], numbered_indicator.observations.pluck("text")
  end

  private

  def open_episode
    Rag::ActiveEpisode.open(correlation_id: "query:seed", now: Time.current)
  end

  def seeded_indicator(question)
    episode = open_episode
    episode.pending_question = question
    episode.append_observation!("el LED está encendido", correlation_id: "query:seed")
    episode
  end

  def apply_legacy(episode, turn, observations: [])
    raw = {
      "move" => "report", "assertions" => [], "observations" => observations,
      "pending_resolution" => nil, "clarification_target" => nil
    }
    perception = Rag::TurnPerception.build(raw, turn: turn, episode: episode, catalog: nil, viewer_account: nil)
    assert_not perception.indexed?
    reduce(episode, perception, turn)
  end

  def apply_reading(episode, turn, identity: nil)
    spans = Rag::TurnSpans.new(turn)
    prompt = spans.to_prompt
    chosen = prompt.find { |row| row["text"].start_with?("La puerta sigue abierta") }
    reading = prompt.find { |row| row["text"].include?("marca 0") }
    raw = {
      "move" => "report", "identities" => [], "observations" => [ chosen.fetch("index") ],
      "clarification_target" => nil, "new_work_evidence" => -1, "checks" => [], "replies" => [],
      "symptom" => { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 }, "search" => []
    }
    if identity
      raw["identities"] = [ { "span" => identity, "act" => "assert", "slot_hint" => nil } ]
    else
      raw["replies"] = [ { "part_id" => "p1", "state" => "complete", "spans" => [ reading.fetch("index") ], "missing" => [] } ]
      raw["checks"] = [ { "span" => chosen.fetch("index"), "status" => "done", "result_span" => reading.fetch("index") } ]
    end
    indexed = Rag::NumberedPerception.new(raw, spans: spans, episode: episode, turn: turn)
    perception = Rag::TurnPerception.build(
      indexed.payload, turn: turn, episode: episode, catalog: nil, viewer_account: nil, indexed: indexed
    )
    reduce(episode, perception, turn)
  end

  def apply_numbered(episode, turn, observations: [], supersedes_prior: nil)
    spans = Rag::TurnSpans.new(turn)
    prompt = spans.to_prompt
    indexes = observations.map { |text| prompt.find { |row| row["text"] == text }.fetch("index") }
    raw = {
      "move" => "report", "identities" => [], "observations" => indexes, "clarification_target" => nil,
      "new_work_evidence" => -1, "checks" => [], "replies" => [],
      "symptom" => { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 }, "search" => []
    }
    raw["supersedes"] = [ { "span" => indexes.sole, "prior" => supersedes_prior } ] unless supersedes_prior.nil?
    indexed = Rag::NumberedPerception.new(raw, spans: spans, episode: episode, turn: turn)
    perception = Rag::TurnPerception.build(raw, turn: turn, episode: episode, catalog: nil, viewer_account: nil, indexed: indexed)
    reduce(episode, perception, turn)
  end

  def reduce(episode, perception, turn)
    Rag::WorkContextReducer.apply!(
      episode: episode, perception: perception, decision: nil,
      turn: turn, correlation_id: "query:trial", now: Time.current
    )
    perception
  end
end
