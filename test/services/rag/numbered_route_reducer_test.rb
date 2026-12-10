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

  test "a fact stated beside a request about the check is kept and the check stays open" do
    episode = open_episode
    episode.pending_question = { "type" => "documented_context", "question" => "¿Qué lectura dejó la prueba?",
                                 "purpose" => "diagnostic", "targets" => [], "asked_cid" => "query:seed" }
    Rag::AnswerContract.stamp!(episode)
    pending = episode.pending_question.deep_dup
    fact = "El historial muestra Er2 dos veces en el piso 3."
    turn = "#{fact} ¿Qué significa que el circuito esté abierto?"

    perception = apply_numbered(episode, turn, move: "review_check", route: true, observations: [ fact ])
    reloaded = Rag::ActiveEpisode.parse(episode.to_h)

    assert_equal "review_check", perception.move
    assert_includes reloaded.observations.pluck("text"), fact
    assert_equal pending, reloaded.pending_question
    assert_empty reloaded.replies
  end

  test "a request alone about the check stores no observation" do
    episode = open_episode
    episode.pending_question = { "type" => "documented_context", "question" => "¿Qué lectura dejó la prueba?",
                                 "purpose" => "diagnostic", "targets" => [], "asked_cid" => "query:seed" }
    Rag::AnswerContract.stamp!(episode)
    turn = "¿Qué significa que el circuito esté abierto?"

    apply_numbered(episode, turn, move: "review_check", route: true)

    assert_empty Rag::ActiveEpisode.parse(episode.to_h).observations
  end

  test "a review move that carries a target keeps its meaning instead of being rejected" do
    episode = open_episode
    episode.pending_question = { "type" => "documented_context", "question" => "¿Qué lectura dejó la prueba?",
                                 "purpose" => "diagnostic", "targets" => [], "asked_cid" => "query:seed" }
    Rag::AnswerContract.stamp!(episode)
    turn = "¿Dónde mido eso?"
    raw = {
      "move" => "review_check", "identities" => [], "observations" => [], "clarification_target" => "referent",
      "new_work_evidence" => -1, "checks" => [], "replies" => [],
      "symptom" => { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 }, "search" => []
    }

    parsed = Rag::NumberedPerception.new(raw, spans: Rag::TurnSpans.new(turn), episode: episode, turn: turn)

    assert_empty parsed.errors
    assert_equal "review_check", parsed.payload.fetch("move")
    assert_nil parsed.payload.fetch("clarification_target")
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
    assert_includes decision.clarification, pending.fetch("question")
    assert_includes decision.clarification, pending.dig("shown", "question")
  end

  test "a controller stated in an unclear turn is kept while the documented check stays open" do
    episode = open_episode
    episode.pending_question = { "type" => "documented_context", "question" => "¿Qué mostraba la pantalla antes del corte?",
                                 "purpose" => "diagnostic", "targets" => [], "asked_cid" => "query:seed" }
    Rag::AnswerContract.stamp!(episode)
    pending = episode.pending_question.deep_dup
    turn = "No sé si sigo en el mismo tablero o ya es el de otra parada. El controlador que tengo ahora es un GECB."

    perception = apply_numbered(episode, turn, move: "unclear", clarification_target: "work_relation", route: true,
      identities: [ { "span" => "GECB", "act" => "assert", "slot_hint" => "controller" } ])
    reloaded = Rag::ActiveEpisode.parse(episode.to_h)

    assert_equal "unclear", perception.move
    assert_equal "GECB", reloaded.fact("controller")&.dig("value")
    assert_equal pending, reloaded.pending_question
    assert_empty reloaded.replies
  end

  test "an unclear turn without a route decision still keeps the stated controller" do
    episode = open_episode
    turn = "No sé si sigo en el mismo tablero o ya es el de otra parada. El controlador que tengo ahora es un GECB."

    perception = apply_numbered(episode, turn, move: "unclear", clarification_target: "work_relation",
      identities: [ { "span" => "GECB", "act" => "assert", "slot_hint" => "controller" } ])

    assert_equal "unclear", perception.move
    assert_equal "GECB", Rag::ActiveEpisode.parse(episode.to_h).fact("controller")&.dig("value")
  end

  test "an unclear turn that states no identity writes no fact" do
    episode = open_episode
    episode.pending_question = { "type" => "documented_context", "question" => "¿Qué mostraba la pantalla antes del corte?",
                                 "purpose" => "diagnostic", "targets" => [], "asked_cid" => "query:seed" }
    Rag::AnswerContract.stamp!(episode)
    pending = episode.pending_question.deep_dup
    turn = "No sé si sigo en el mismo tablero o ya es el de otra parada."

    apply_numbered(episode, turn, move: "unclear", clarification_target: "work_relation", route: true)
    reloaded = Rag::ActiveEpisode.parse(episode.to_h)

    assert_nil reloaded.fact("controller")&.dig("value")
    assert_equal pending, reloaded.pending_question
  end

  test "a specified check can be reviewed without settling either open part" do
    episode = open_episode
    episode.pending_question = {
      "type" => "documented_context", "question" => "¿Qué tensión registraste en la entrada de señal?",
      "purpose" => "diagnostic", "targets" => [], "asked_cid" => "query:seed",
      "shown" => { "question" => "¿Qué tensión registraste en la alimentación?", "targets" => [] }
    }
    Rag::AnswerContract.stamp!(episode)
    pending = episode.pending_question.deep_dup
    turn = "¿En qué borne mido la alimentación?"
    part = { "part_id" => "p2", "span" => 0 }

    perception = apply_numbered(episode, turn, move: "review_check", route: true, review_part: part)
    reloaded = Rag::ActiveEpisode.parse(episode.to_h)

    assert_equal "review_check", perception.move
    assert_equal "p2", perception.review_part_id
    assert_equal pending.fetch("shown"), Rag::AnswerContract.open_review_question(reloaded, perception.review_part_id)
    assert_equal pending, reloaded.pending_question
    assert_empty reloaded.replies

    unbound = apply_numbered(episode, turn, move: "review_check", route: true, review_part: part.merge("span" => 999))

    assert_equal "unclear", unbound.move
    assert_nil unbound.review_part_id
  end

  test "a chosen check is refused when the technician's words name neither open check" do
    episode = open_episode
    episode.pending_question = {
      "type" => "documented_context", "question" => "¿Qué tensión registraste en la entrada de señal?",
      "purpose" => "diagnostic", "targets" => [], "asked_cid" => "query:seed",
      "shown" => { "question" => "¿Qué tensión registraste en la alimentación?", "targets" => [] }
    }
    Rag::AnswerContract.stamp!(episode)
    pending = episode.pending_question.deep_dup
    turn = "¿Dónde mido eso?"

    perception = apply_numbered(episode, turn, move: "review_check", route: true, review_part: { "part_id" => "p1", "span" => 0 })
    decision = Rag::RoutePolicy.call(previous: Rag::ActiveEpisode.parse(episode.to_h), perception: perception, focus_count: 0, turn: turn)

    assert_equal "unclear", perception.move
    assert_equal "referent", perception.clarification_target
    assert_nil perception.review_part_id
    assert_equal pending, Rag::ActiveEpisode.parse(episode.to_h).pending_question
    assert decision.clarify_first?
    assert_not decision.performs_retrieval?
  end

  test "a reported reading keeps an unavailable comparison and its intervention block" do
    episode = open_episode
    episode.pending_question = { "type" => "documented_context", "question" => "¿Coincide la tensión medida con la del plano anterior?",
                                 "purpose" => "diagnostic", "targets" => [], "asked_cid" => "query:seed" }
    Rag::AnswerContract.stamp!(episode)
    reading = "Medí 0 V en el borne."
    absence = "No tengo el plano anterior."
    turn = "#{reading} #{absence}"
    reply = { "part_id" => "p1", "state" => "unknown", "spans" => [ 0, 1 ],
              "missing" => [ "la tensión de referencia" ], "blocks_intervention" => true }
    check = { "span" => 0, "status" => "done", "result_span" => 0 }

    apply_numbered(episode, turn, observations: [ reading ], move: "answer_pending", route: true,
      replies: [ reply ], checks: [ check ])
    reloaded = Rag::ActiveEpisode.parse(episode.to_h)

    assert_equal "unknown", reloaded.replies.sole.fetch("state")
    assert_includes reloaded.observations.pluck("text"), reading
    assert_includes episode.answer_report.fetch("intervention_blocked_by"), reloaded.replies.sole.fetch("id")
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

  test "a reading recorded as done does not stay an unavailable answer" do
    episode = open_episode
    episode.pending_question = { "type" => "documented_context", "question" => "¿Qué tensión registraste en la entrada de señal?",
                                 "purpose" => "diagnostic", "targets" => [], "asked_cid" => "query:seed" }
    Rag::AnswerContract.stamp!(episode)
    turn = "Medí 0 V entre J7-4 y J7-9. Reconecté el conector J7."
    prompt = Rag::TurnSpans.new(turn).to_prompt
    reading = prompt.find { |row| row.fetch("text").include?("0 V") }.fetch("index")
    reply = { "part_id" => "p1", "state" => "unknown", "spans" => [ reading ], "missing" => [ "la tensión previa" ] }
    check = { "span" => reading, "status" => "done", "result_span" => reading }

    apply_numbered(episode, turn, move: "answer_pending", route: true, replies: [ reply ], checks: [ check ])
    reloaded = Rag::ActiveEpisode.parse(episode.to_h)

    stored = reloaded.replies.sole
    fragment = turn[stored.fetch("a")...stored.fetch("b")]
    assert_equal "complete", stored.fetch("state")
    assert_equal "located", Rag::TurnPerception.locate(fragment, turn).fetch("status")
  end

  test "the same numbered fragment stays reported when only its delimiter differs" do
    episode = open_episode
    episode.pending_question = { "type" => "documented_context", "question" => "¿Qué tensión registraste en la entrada de señal?",
                                 "purpose" => "diagnostic", "targets" => [], "asked_cid" => "query:seed" }
    Rag::AnswerContract.stamp!(episode)
    turn = "Medí 0 V entre J7-4 y J7-9. Reconecté el conector J7."
    spans = Rag::TurnSpans.new(turn)
    opening = spans.to_prompt.map { |row| spans[row.fetch("index")] }.select { |span| span.start.zero? }
    sentence = opening.max_by(&:finish)
    phrase = opening.find { |span| span.finish < sentence.finish && Rag::TurnSpans.same_numbered_fragment?(sentence, span, turn) }
    assert phrase
    assert_operator sentence.finish, :>, phrase.finish

    reply = { "part_id" => "p1", "state" => "unknown", "spans" => [ span_index(spans, sentence) ], "missing" => [ "la tensión previa" ] }
    check = { "span" => span_index(spans, phrase), "status" => "done", "result_span" => span_index(spans, phrase) }
    apply_numbered(episode, turn, move: "answer_pending", route: true, replies: [ reply ], checks: [ check ])

    assert_equal "complete", Rag::ActiveEpisode.parse(episode.to_h).replies.sole.fetch("state")
  end

  test "a completed check of another fragment leaves an unavailable answer unknown" do
    episode = open_episode
    episode.pending_question = { "type" => "documented_context", "question" => "¿Qué tensión registraste en la entrada de señal?",
                                 "purpose" => "diagnostic", "targets" => [], "asked_cid" => "query:seed" }
    Rag::AnswerContract.stamp!(episode)
    turn = "Medí 0 V entre J7-4 y J7-9. Reconecté el conector J7."
    spans = Rag::TurnSpans.new(turn)
    reading = spans.to_prompt.filter_map { |row| spans[row.fetch("index")] if spans[row.fetch("index")].start.zero? }.max_by(&:finish)
    other = spans.to_prompt.map { |row| spans[row.fetch("index")] }.find { |span| span.start != reading.start }
    reply = { "part_id" => "p1", "state" => "unknown", "spans" => [ span_index(spans, reading) ], "missing" => [ "la fuente pedida" ] }
    check = { "span" => span_index(spans, other), "status" => "done", "result_span" => span_index(spans, other) }

    apply_numbered(episode, turn, move: "answer_pending", route: true, replies: [ reply ], checks: [ check ])

    assert_equal "unknown", Rag::ActiveEpisode.parse(episode.to_h).replies.sole.fetch("state")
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

  def span_index(spans, span)
    spans.to_prompt.find { |row| spans[row.fetch("index")] == span }.fetch("index")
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

  def apply_numbered(episode, turn, observations: [], identities: [], supersedes_prior: nil, move: "report", route: false,
                     replies: [], checks: [], review_part: nil, clarification_target: nil)
    spans = Rag::TurnSpans.new(turn)
    prompt = spans.to_prompt
    indexes = observations.map { |text| prompt.find { |row| row["text"] == text }.fetch("index") }
    raw = {
      "move" => move, "identities" => identities, "observations" => indexes, "clarification_target" => clarification_target,
      "new_work_evidence" => -1, "checks" => checks, "replies" => replies,
      "symptom" => { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 }, "search" => []
    }
    raw["review_part"] = review_part if review_part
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
