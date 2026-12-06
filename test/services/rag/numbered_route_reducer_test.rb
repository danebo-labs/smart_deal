# frozen_string_literal: true

require "test_helper"

class Rag::NumberedRouteReducerTest < ActiveSupport::TestCase
  READING = "Medí 0 en AX1-53/BX2"

  test "a reading the interpreter left unselected stays in the reloaded state" do
    turn = "La puerta sigue abierta. El indicador marca 0."
    episode = open_episode
    apply_reading(episode, turn)
    reloaded = Rag::ActiveEpisode.parse(episode.to_h)

    assert episode.observations.any? { |row| row["text"].include?("marca 0") }
    assert reloaded.observations.any? { |row| row["text"].include?("marca 0") }

    asserted = open_episode
    apply_reading(asserted, turn, identity: "marca 0")
    assert Rag::ActiveEpisode.parse(asserted.to_h).observations.any? { |row| row["text"].include?("marca 0") }
  end

  test "FIELD_CHECK_OUTCOME=false still keeps a reading the interpreter left unselected" do
    episode = open_episode
    apply_reading(episode, "La puerta sigue abierta. El indicador marca 0.")

    assert episode.observations.any? { |row| row["text"].include?("marca 0") }
  end

  test "a numbered selection keeps only the perception observations" do
    episode = open_episode
    perception = apply_numbered(episode, READING, observations: [ READING ])

    assert perception.indexed?
    assert_equal perception.observations, episode.observations.pluck("text")
    assert_equal [ READING ], episode.observations.pluck("text")
  end

  test "a request about the diagnostic check leaves the same part open" do
    episode = open_episode
    episode.pending_question = { "type" => "documented_context", "question" => "¿Qué lectura dejó la prueba?",
                                 "purpose" => "diagnostic", "targets" => [], "asked_cid" => "query:seed" }
    Rag::AnswerContract.stamp!(episode)
    pending = episode.pending_question.deep_dup
    turn = "¿En qué punto hago esa comprobación?"

    perception = apply_numbered(episode, turn, move: "review_check", route: true)
    reloaded = Rag::ActiveEpisode.parse(episode.to_h)
    outcome = Rag::CheckOutcome.new(episode: reloaded, session: nil, correlation_id: "query:trial",
      perception_move: perception.move)

    assert_equal "review_check", perception.move
    assert_equal pending, reloaded.pending_question
    assert_empty reloaded.replies
    assert_empty reloaded.observations
    assert_equal [ "repetir" ], Rag::NextStep.offer(episode: reloaded, outcome: outcome, diagnosis: nil).fetch(:actions)
  end

  test "an indirect request stays unresolved when more than one diagnostic check is open" do
    episode = open_episode
    episode.pending_question = {
      "type" => "documented_context", "question" => "¿Qué tensión registraste en la entrada de señal?",
      "purpose" => "diagnostic", "targets" => [], "asked_cid" => "query:seed",
      "shown" => { "question" => "¿Qué tensión registraste en la alimentación?", "targets" => [] }
    }
    Rag::AnswerContract.stamp!(episode)
    pending = episode.pending_question.deep_dup
    turn = "¿Dónde mido eso?"

    perception = apply_numbered(episode, turn, move: "review_check", route: true)
    reloaded = Rag::ActiveEpisode.parse(episode.to_h)
    decision = Rag::RoutePolicy.call(previous: reloaded, perception: perception, focus_count: 0, turn: turn)

    assert_equal 2, Rag::AnswerContract.open_parts(episode).size
    assert_equal "unclear", perception.move
    assert_equal "referent", perception.clarification_target
    assert_equal pending, reloaded.pending_question
    assert decision.clarify_first?
    assert_not decision.performs_retrieval?
  end

  test "a bound result takes precedence over the review move" do
    episode = open_episode
    episode.pending_question = { "type" => "documented_context", "question" => "¿Qué lectura dejó la prueba?",
                                 "purpose" => "diagnostic", "targets" => [], "asked_cid" => "query:seed" }
    Rag::AnswerContract.stamp!(episode)
    turn = "Medí 23,8 Vcc durante la prueba. ¿Así era?"
    reply = { "part_id" => "p1", "state" => "complete", "spans" => [ 0 ], "missing" => [] }

    perception = apply_numbered(episode, turn, move: "review_check", route: true, replies: [ reply ])
    reloaded = Rag::ActiveEpisode.parse(episode.to_h)

    assert_equal "answer_pending", perception.move
    assert_equal "complete", Rag::AnswerContract.part_state(reloaded, "p1")
    assert_includes reloaded.observations.pluck("text"), "Medí 23,8 Vcc durante la prueba."
  end

  test "a rejected code fragment cannot overwrite the reported code after reload" do
    episode = open_episode
    apply_numbered(episode, "El historial registró BX27.", identities: [ fault_identity("BX27") ])
    valid = Rag::ActiveEpisode.parse(episode.to_h).fact("fault_code")
    assert_equal "BX27", valid.fetch("value")

    turn = "El historial muestra ahora A32.4. La compuerta sigue abierta."
    perception = apply_numbered(episode, turn, identities: [ fault_identity("A32") ], observations: [ "La compuerta sigue abierta." ])
    reloaded = Rag::ActiveEpisode.parse(episode.to_h)

    assert_empty perception.facts
    assert_equal valid, reloaded.fact("fault_code")
    assert_includes reloaded.observations.pluck("text"), "El historial muestra ahora A32.4"
    assert_includes reloaded.observations.pluck("text"), "La compuerta sigue abierta."
  end

  test "a disputed controller pauses the documented check and a confirmed choice restores it" do
    episode = open_episode
    controller = ->(span, act = "assert") { { "span" => span, "act" => act, "slot_hint" => "controller" } }
    apply_numbered(episode, "El controlador es GECB.", identities: [ controller.call("GECB") ])
    prior = episode.fact("controller").deep_dup
    episode.pending_question = { "type" => "documented_context", "question" => "¿Cómo terminó el ciclo?", "targets" => [], "purpose" => "safety" }
    Rag::AnswerContract.stamp!(episode)
    check = episode.pending_question.deep_dup

    turn = "El controlador es TCBC. La compuerta volvió a detenerse."
    apply_numbered(episode, turn, move: "correct", identities: [ controller.call("GECB", "negate"), controller.call("TCBC") ],
      observations: [ "La compuerta volvió a detenerse." ], route: true)
    episode = Rag::ActiveEpisode.parse(episode.to_h)

    assert_equal prior, episode.fact("controller")
    assert_equal "TCBC", episode.conflicts.sole.fetch("candidate")
    assert_nil episode.fact("model")
    assert_includes episode.observations.pluck("text"), "La compuerta volvió a detenerse."
    assert_equal "correction_target", episode.pending_question.fetch("type")
    assert_equal check, episode.pending_question.fetch("resume_check")

    apply_numbered(episode, "Confirmo TCBC.", identities: [ controller.call("TCBC") ], route: true)
    episode = Rag::ActiveEpisode.parse(episode.to_h)

    assert_equal "TCBC", episode.fact("controller").fetch("value")
    assert_empty episode.conflicts
    assert_equal check, episode.pending_question
  end

  test "a new observed fault keeps the previously confirmed event with its provenance" do
    episode = open_episode
    apply_numbered(episode, "El historial registró BX27.", identities: [ fault_identity("BX27") ])
    prior = episode.fact("fault_code").except("status")

    apply_numbered(episode, "En otro ciclo el historial registró A32.4.",
      identities: [ fault_identity("A32.4").merge("fault_evidence_span" => 0) ], route: true)
    episode = Rag::ActiveEpisode.parse(episode.to_h)

    assert_equal "A32.4", episode.fact("fault_code").fetch("value")
    assert_equal [ prior ], episode.prior_faults
    assert_empty episode.conflicts

    apply_numbered(episode, "Podría ser CX2.", identities: [ fault_identity("CX2") ], route: true)
    episode = Rag::ActiveEpisode.parse(episode.to_h)

    assert_equal "A32.4", episode.fact("fault_code").fetch("value")
    assert_equal [ prior ], episode.prior_faults
    assert_equal "CX2", episode.conflicts.sole.fetch("candidate")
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

  def fault_identity(span)
    { "span" => span, "act" => "assert", "slot_hint" => "fault_code" }
  end

  def apply_numbered(episode, turn, observations: [], identities: [], supersedes_prior: nil, move: "report", route: false, replies: [])
    spans = Rag::TurnSpans.new(turn)
    prompt = spans.to_prompt
    indexes = observations.map { |text| prompt.find { |row| row["text"] == text }.fetch("index") }
    raw = {
      "move" => move, "identities" => identities, "observations" => indexes, "clarification_target" => nil,
      "new_work_evidence" => -1, "checks" => [], "replies" => replies,
      "symptom" => { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 }, "search" => []
    }
    raw["supersedes"] = [ { "span" => indexes.sole, "prior" => supersedes_prior } ] unless supersedes_prior.nil?
    indexed = Rag::NumberedPerception.new(raw, spans: spans, episode: episode, turn: turn)
    perception = Rag::TurnPerception.build(raw, turn: turn, episode: episode,
      catalog: Rag::DocumentIdentityCatalog.current, viewer_account: nil, indexed: indexed)
    decision = Rag::RoutePolicy.call(previous: episode, perception: perception, focus_count: 0, turn: turn) if route
    reduce(episode, perception, turn, decision: decision)
  end

  def reduce(episode, perception, turn, decision: nil)
    Rag::WorkContextReducer.apply!(
      episode: episode, perception: perception, decision: decision,
      turn: turn, correlation_id: "query:trial", now: Time.current
    )
    perception
  end
end
