# frozen_string_literal: true

require "test_helper"

class Rag::TurnPerceptionTest < ActiveSupport::TestCase
  setup do
    @owner = accounts(:legacy)
    @other = accounts(:climb)
    @uid = SecureRandom.uuid
    @key = "manuals/#{@uid}.pdf"
    KbDocument.create!(
      account: @owner, s3_key: @key, display_name: "Monarch book", document_uid: @uid, aliases: []
    )
    @catalog = Rag::DocumentIdentityCatalog.new({
      "documents" => [
        {
          "account_id" => @owner.id.to_s,
          "document_id" => @uid,
          "s3_key" => @key,
          "display_name" => "Monarch",
          "brands" => [ "MONARCH" ],
          "designators" => [
            { "value" => "NICE3000", "type" => "controller" },
            { "value" => "NICE1000", "type" => "controller" }
          ],
          "generic" => false,
          "confirmed" => true
        }
      ]
    })
  end

  test "one long field does not discard the short identity in the same tool" do
    long_observation = "la puerta no cierra " * 12
    assert_operator long_observation.length, :>, Rag::ActiveEpisode::MAX_OBSERVATION_CHARS
    long_span = "revisando el tablero #{'norte ' * 8}sin marca visible"
    assert_operator long_span.length, :>, Rag::ActiveEpisode::MAX_VALUE_CHARS
    turn = "MONARCH NICE3000 #{long_span}. #{long_observation}"
    result = perceive(
      report([
        assert_span("MONARCH NICE3000", "controller"),
        assert_span(long_span)
      ]).merge("observations" => [ long_observation ]),
      turn
    )

    assert result.valid
    assert_nil result.invalid_reason
    assert result.observations.any?
    assert result.observations.all? { |text| text.length <= Rag::ActiveEpisode::MAX_OBSERVATION_CHARS }
    assert_includes result.observations.join(" "), "la puerta no cierra"
    assert_equal [ "MONARCH NICE3000" ], result.identities.map(&:span).uniq
    assert_includes result.field_rejections.pluck("reason"), "over_length"
  end

  test "a long observation keeps the symptom sentences and the short identity" do
    symptom = "la puerta empieza a cerrar y vuelve a abrirse sola"
    led = "el LED está encendido y no observo una obstrucción mecánica"
    pending = "no he revisado la sensibilidad de reapertura"
    switch = "SW4 está en OFF y el modo es esclavo"
    blob = "#{symptom}. #{led}. #{pending}. #{switch}."
    assert_operator blob.length, :>, Rag::ActiveEpisode::MAX_OBSERVATION_CHARS
    turn = "Estoy con MONARCH NICE3000. #{blob}"
    result = perceive(
      report([ assert_span("MONARCH NICE3000", "controller") ]).merge("observations" => [ blob ]),
      turn
    )

    assert result.valid
    assert_equal [ "MONARCH NICE3000" ], result.identities.map(&:span).uniq
    assert result.observations.all? { |text| text.length <= Rag::ActiveEpisode::MAX_OBSERVATION_CHARS }
    joined = result.observations.join(" ")
    [ symptom, led, pending, switch ].each { |phrase| assert_includes joined, phrase }
    assert_not_includes result.field_rejections.pluck("reason"), "over_length"
  end

  test "a long assertion keeps the brand and designator window inside it" do
    window = "MONARCH NICE3000"
    span = "el operador del rellano #{window} con la puerta abierta del pasillo principal"
    assert_operator span.length, :>, Rag::ActiveEpisode::MAX_VALUE_CHARS
    turn = "Estoy con #{span} y la puerta no cierra"
    result = perceive(report([ assert_span(span, "manufacturer") ]), turn)

    assert result.valid
    assert_equal [ window ], result.identities.map(&:span).uniq
    assert_empty result.field_rejections
  end

  test "a clause sent as the identity span keeps only its plate token" do
    turn = "Estoy viendo un ZQ7. El Er2"
    result = perceive(report([ assert_span("Estoy viendo un ZQ7.", "model"), assert_span("Er2", "fault_code") ]), turn)

    assert result.valid
    assert_includes result.identities.map(&:span), "ZQ7"
    assert_not_includes result.identities.map(&:span), "Estoy viendo un ZQ7."
    assert_includes result.adjustments.pluck("rule"), "identity_label_narrowed"
  end

  test "a clause without one plate token, or not typed as the equipment, is not narrowed" do
    floor = "la puerta del piso 1 no cierra"
    two = "cambié ZQ7 por ZQ8 ayer"
    reading = "SW4 está en OFF"
    result = perceive(report([ assert_span(floor, "model"), assert_span(two, "model"), assert_span(reading) ]),
                      "#{floor}. #{two}. #{reading}")

    assert_not_includes result.identities.map(&:span), "1"
    assert_not_includes result.identities.map(&:span), "SW4"
    assert_not_includes result.adjustments.pluck("rule"), "identity_label_narrowed"
  end

  test "an extra tool key invalidates the perception" do
    result = perceive({ "move" => "report", "assertions" => [], "observations" => [], "pending_resolution" => nil, "route" => "ready" }, "hola")

    assert_not result.valid
    assert_equal "invalid_schema", result.invalid_reason
    assert_empty result.identities
  end

  test "orthographic equivalents have whole-span evidence" do
    assert Rag::TurnPerception.literal_fragment?("fotocélula", "fotocelula")
    assert Rag::TurnPerception.literal_fragment?("KP-VS", "El parámetro KP‑VS es de 2,5")
    assert_not Rag::TurnPerception.literal_fragment?("fotocélula", "dos fotocelulas")
    assert_not Rag::TurnPerception.literal_fragment?("LED de fotocélula", "fotocelula")
    assert_not Rag::TurnPerception.literal_fragment?("señal 21", "señal 121")
    assert_not Rag::TurnPerception.literal_fragment?("señal 21 está activada", "señal 21 no esta activada")
    assert Rag::TurnPerception.literal_fragment?("señal 21", "SEÑAL 21")
    assert_not Rag::TurnPerception.literal_fragment?("señal 21", "senal 21")
    assert Rag::TurnPerception.literal_fragment?("No observé el LED", "No observe el LED")
    located = Rag::TurnPerception.locate("No observé el LED", "No observe el LED 3")
    assert_equal "located", located["status"]
    assert_equal "No observe el LED", located["fragment"]
    enie = Rag::TurnPerception.locate("SEÑAL 21", "La señal 21 quedó")
    assert_equal "located", enie["status"]
    assert_equal "señal 21", enie["fragment"]
  end

  test "a dot typed for a space still has whole-span evidence, only with the check outcome flag" do
    turn = "Después la puerta cerró por completo y el 0102 no.volvio a registrarse durante la.prueba . No llegamos a verificar DCL"
    span = "el 0102 no volvió a registrarse durante la prueba"

    assert Rag::TurnPerception.literal_fragment?(span, turn)
    assert_not Rag::TurnPerception.literal_fragment?("el 0102 volvió a registrarse durante la prueba", turn)
    assert_not Rag::TurnPerception.literal_fragment?("tension de 3 5 V", "tension de 3.5 V")
    assert Rag::TurnPerception.literal_fragment?(span, turn)
  end

  test "a span that is not in the turn is rejected and is not a fact" do
    result = perceive(report([ assert_span("NICE3000") ]), "hola")

    assert result.valid
    assert_empty result.identities
    assert_equal "not_literal", result.field_rejections.first["reason"]
  end

  test "Q2 stays a mention and does not become a fault code" do
    raw = report([ { "span" => "Q2", "act" => "assert", "slot_hint" => "fault_code" } ])

    unfocused = perceive(raw, "¿Que es Q2?")
    assert_equal [ "mention" ], unfocused.identities.map(&:kind)
    assert_equal "Q2", unfocused.mentions.first.value
    assert_empty unfocused.facts

    focused = perceive(raw, "¿Que es Q2?")
    assert_empty focused.facts
    assert_equal "mention", focused.identities.first.act
  end

  test "a literal alphabetic fault assertion keeps user provenance across different phrasing and equipment" do
    first = "Tras detenerse el equipo quedó EA en el visor"
    paraphrase = perceive(report([ assert_span("EA", "fault_code") ]).merge("observations" => [ first ]), first)
    assert_equal [ "EA", "user" ], paraphrase.facts.find { |fact| fact.slot == "fault_code" }.then { |fact| [ fact.value, fact.source ] }

    symptom = "al intentar partir quedó BF en la pantalla"
    other_equipment = perceive(report([ assert_span("NICE1000", "controller"), assert_span("BF", "fault_code") ])
      .merge("observations" => [ symptom ]), "Estoy con un Monarch NICE1000 y #{symptom}")
    assert_equal [ "NICE1000", "BF" ], other_equipment.facts.map(&:value)
    assert_equal %w[user user], other_equipment.facts.map(&:source)

    mention = perceive(report([ { "span" => "BF", "act" => "mention", "slot_hint" => "fault_code" } ])
      .merge("observations" => [ "El equipo se detuvo" ]), "El equipo se detuvo. ¿Qué significa BF?")
    assert_empty mention.facts
  end

  test "a generic literal stays an untyped identifier" do
    result = perceive(report([ assert_span("ABC900", "controller") ]), "El controlador es ABC900")

    assert_equal [ "identifier" ], result.identities.map(&:kind)
    assert_nil result.identities.first.slot
    assert_nil result.identities.first.source
    assert_empty result.facts
  end

  test "a pending controller answer types an uncatalogued value as user" do
    episode = Rag::ActiveEpisode.open(correlation_id: "query:1", now: Time.current)
    episode.pending_question = { "type" => "controller" }
    episode.pending_fact = { "subject" => "controller", "correlation_id" => "query:1" }

    result = perceive(
      answer("value", [ assert_span("ABC900", "model") ]),
      "ABC900",
      episode: episode
    )

    fact = result.facts.first
    assert_equal "answer_pending", result.move
    assert_equal "controller", fact.slot
    assert_equal "ABC900", fact.value
    assert_equal "user", fact.source
    assert_equal "model", result.catalog_disagreements.first["hint"]
  end

  # Live Haiku 5.5 tool input for "No puedo ver el rótulo." (cea1 and cea2).
  test "a null root key and a note on a schema key are dropped and the pending answer stays" do
    episode = Rag::ActiveEpisode.open(correlation_id: "query:1", now: Time.current)
    episode.pending_question = { "type" => "controller" }
    episode.pending_fact = { "subject" => "controller", "correlation_id" => "query:1" }
    raw = answer("unknown", []).merge(
      "observations" => [ "No puedo ver el rótulo." ], "pending_resolution_note" => "unknown",
      "checks" => [], "part_replies" => [], "pending" => nil
    )

    result = perceive(raw, "No puedo ver el rótulo.", episode: episode)
    assert result.valid
    assert_equal "answer_pending", result.move
    assert_equal "unknown", result.pending_resolution
    assert_equal({ "valid" => true, "reason" => nil }, Rag::InterpreterPayloadContract.evaluate(raw, sent_turn: "No puedo ver el rótulo.").except("normalized"))

    [ { "pending" => { "type" => "controller" } }, { "route" => "ready" }, { "pending_resolution_note" => [ "unknown" ] } ].each do |extra|
      assert_not perceive(raw.merge(extra), "No puedo ver el rótulo.", episode: episode).valid, extra.inspect
    end
  end

  # Thyssen T11 of 2026-11-19: Haiku added "pending_question_note", which is
  # not a prefix of any schema key. It voided a valid turn as invalid_schema.
  test "any scalar note key is inert and a note holding a list or object is still a defect" do
    episode = Rag::ActiveEpisode.open(correlation_id: "query:1", now: Time.current)
    episode.pending_question = { "type" => "controller" }
    episode.pending_fact = { "subject" => "controller", "correlation_id" => "query:1" }
    raw = answer("unknown", []).merge(
      "observations" => [ "No puedo ver el rótulo." ], "pending_question_note" => "none", "free_note" => 3
    )

    result = perceive(raw, "No puedo ver el rótulo.", episode: episode)
    assert result.valid, result.invalid_reason
    assert_equal %w[free_note pending_question_note],
      result.adjustments.select { |row| row["rule"] == "drop_extra_key" }.pluck("datum").sort

    [ { "pending_question_note" => [ "x" ] }, { "pending_question_note" => { "a" => 1 } }, { "pending_question" => "none" } ].each do |extra|
      assert_not perceive(raw.merge(extra), "No puedo ver el rótulo.", episode: episode).valid, extra.inspect
    end
  end

  # Thyssen T11, live round 1 (20261119T222529Z): Haiku returned
  # "pending_questions_part_replies": [] next to the real part_replies. An
  # empty list holds nothing the contract reads, but it voided the turn and
  # p8 complete was never stored. With FIELD_CHECK_OUTCOME on it is inert.
  test "FIELD_CHECK_OUTCOME treats an empty list or object under an unknown key as inert" do
    turn = JSON.parse(
      Rails.root.join("test/fixtures/files/field_companion/pilot_2026_11_19.json").read
    ).fetch("cases").fetch("28").fetch("turns").fetch(10)
    message = turn.fetch("message")
    raw = turn.fetch("tool").merge(
      "pending_resolution_hint" => "value", "pending_questions_part_replies" => [], "empty_object" => {}
    )
    episode = Rag::ActiveEpisode.open(correlation_id: "query:1", now: Time.current)
    episode.pending_question = { "type" => "documented_context", "question" => "¿Sigue marcando EA?",
      "id" => "q8", "parts" => [ { "id" => "p8", "role" => "main", "text" => "¿Sigue marcando EA?" } ] }

    result = perceive(raw, message, episode: episode)
    assert result.valid, result.invalid_reason
    dropped = result.adjustments.select { |row| row["rule"] == "drop_extra_key" }.pluck("datum")
    assert_empty %w[empty_object pending_questions_part_replies pending_resolution_hint] - dropped
    assert_not perceive(raw.merge("pending_questions_part_replies" => [ "x" ]), message, episode: episode).valid
    assert_not perceive(raw.merge("pending_questions_part_replies" => { "a" => 1 }), message, episode: episode).valid
    assert perceive(raw, message, episode: episode).valid
  end

  test "a controller correction types the uncatalogued replacement from the negated slot" do
    episode = Rag::ActiveEpisode.open(correlation_id: "query:1", now: Time.current)
    episode.write_fact!("controller", status: "known", value: "NICE3000", source: "catalog", correlation_id: "query:1", at: Time.current.iso8601)

    result = perceive(
      {
        "move" => "correct",
        "assertions" => [ negate_span("NICE3000"), assert_span("ABC900", "model") ],
        "observations" => [],
        "pending_resolution" => nil,
        "clarification_target" => nil
      },
      "No, no es NICE3000. Es ABC900.",
      episode: episode
    )

    fact = result.facts.first
    assert_equal "correct", result.move
    assert_equal "controller", fact.slot
    assert_equal "ABC900", fact.value
    assert_equal "user", fact.source
    assert result.identities.any? { |item| item.kind == "negate" && item.slot == "controller" }
  end

  test "an exact authorized designator overrides the hint and carries the manufacturer" do
    result = perceive(report([ assert_span("NICE3000", "model") ]), "Es NICE3000")

    fact = result.facts.first
    assert_equal "controller", fact.slot
    assert_equal "NICE3000", fact.value
    assert_equal "user", fact.source
    assert_equal "MONARCH", fact.manufacturer
    assert_equal "model", result.catalog_disagreements.first["hint"]
    assert_equal "controller", result.catalog_disagreements.first["catalog"]
  end

  test "an exact authorized brand writes manufacturer" do
    result = perceive(report([ assert_span("Monarch", "controller") ]), "Es Monarch")

    fact = result.facts.first
    assert_equal "manufacturer", fact.slot
    assert_equal "MONARCH", fact.value
    assert_equal "user", fact.source
  end

  test "a private catalog identity does not type another tenant" do
    result = perceive(report([ assert_span("NICE3000", "controller") ]), "NICE3000", viewer: @other)

    assert_equal [ "identifier" ], result.identities.map(&:kind)
    assert_nil result.identities.first.manufacturer
    assert_empty result.facts
  end

  test "a missing viewer does not read the catalog" do
    result = perceive(report([ assert_span("NICE3000", "controller") ]), "NICE3000", viewer: nil)

    assert_empty result.facts
    assert_equal "identifier", result.identities.first.kind
  end

  test "correct without an active negate becomes unclear and mutates nothing" do
    result = perceive(
      {
        "move" => "correct",
        "assertions" => [ negate_span("NICE3000"), assert_span("ABC900") ],
        "observations" => [ "intenta cerrar de nuevo" ],
        "pending_resolution" => nil,
        "clarification_target" => nil
      },
      "No, no es NICE3000. Es ABC900. intenta cerrar de nuevo"
    )

    assert_equal "unclear", result.move
    assert_equal "correction_target", result.clarification_target
    assert_empty result.identities
    assert_empty result.observations
  end

  test "a correct perception with both spans rejects the old value and stores the replacement" do
    episode = fact_episode("model", "KONE")
    turn = "No es KONE, es OTIS"
    result = perceive(correct_payload([ negate_span("KONE"), assert_span("OTIS") ]), turn, episode: episode)
    decision = settle(episode, result, turn)

    assert_equal "correct", result.move
    assert_nil result.clarification_target
    assert_includes episode.rejected.pluck("value"), "KONE"
    assert_includes active_values(episode), "OTIS"
    assert decision.performs_retrieval?
  end

  test "a correct assert without a negate downgrades and mutates nothing" do
    episode = fact_episode("model", "KONE")
    turn = "No es KONE, es OTIS"
    result = perceive(correct_payload([ assert_span("OTIS") ]), turn, episode: episode)
    decision = settle(episode, result, turn)

    assert_equal "unclear", result.move
    assert_equal "correction_target", result.clarification_target
    assert_empty result.identities
    assert_equal "KONE", episode.fact("model")["value"]
    assert_empty episode.rejected
    assert_not decision.performs_retrieval?
  end

  test "a correct assert does not treat a stored prefix inside the replacement as a negate" do
    episode = fact_episode("controller", "VF5")
    turn = "Creo que es VF50"
    result = perceive(correct_payload([ assert_span("VF50") ]), turn, episode: episode)
    decision = settle(episode, result, turn)

    assert_equal "unclear", result.move
    assert_equal "correction_target", result.clarification_target
    assert_empty result.identities
    assert_equal "VF5", episode.fact("controller")["value"]
    assert_empty episode.rejected
    assert_not decision.performs_retrieval?
  end

  test "a correct assert does not negate a stored designator that is a prefix of the new one" do
    episode = fact_episode("controller", "NICE300")
    turn = "Es NICE3000"
    result = perceive(correct_payload([ assert_span("NICE3000") ]), turn, episode: episode)
    settle(episode, result, turn)

    assert_equal "unclear", result.move
    assert_equal "correction_target", result.clarification_target
    assert_empty result.identities
    assert_equal "NICE300", episode.fact("controller")["value"]
    assert_empty episode.rejected
    assert_nil episode.fact("model")
  end

  test "an omitted negate is recovered when the turn denies one current identifier" do
    episode = label_episode("Chapa nivel 2")
    episode_id = episode.episode_id
    turn = "Me equivoqué de etiqueta: estoy siguiendo Chapa nivel 3, no Chapa nivel 2."
    result = nil
    events = Rag::ValidationCapture.capture {
      result = perceive(correct_payload([ assert_span("Chapa nivel 3", "designator") ]), turn, episode: episode)
    }
    decision = settle(episode, result, turn)
    query = Rag::QueryComposer.call(state: episode, turn: turn, perception: result, decision: decision)
    later = Rag::QueryComposer.call(
      state: episode, turn: "¿Dónde queda entonces?", perception: nil, decision: decision
    )
    applied = events.find { |row| row["kind"] == "perception_applied" }
    current = episode.identifiers.find { |item| item["value"] == "Chapa nivel 3" }
    rejected = episode.rejected.find { |item| item["value"] == "Chapa nivel 2" }

    assert_equal "correct", result.move
    assert_nil result.clarification_target
    assert_equal "identifier", result.identities.find { |item| item.act == "negate" }.slot
    assert_equal "user", current["source"]
    assert_equal "seed", current["correlation_id"]
    assert_equal "identifier", rejected["slot"]
    assert_includes episode.identifiers.pluck("value"), "Elemont MH"
    assert_not_includes episode.identifiers.pluck("value"), "Chapa nivel 2"
    assert_equal "Elemont", episode.fact("manufacturer")["value"]
    assert_equal "user", episode.fact("manufacturer")["source"]
    assert_equal "En el plano seleccionado veo referencias a seguridad de puerta y a chapa", episode.goal["text"]
    assert_nil episode.pending_question
    assert_equal episode_id, episode.episode_id
    assert_includes query, "Chapa nivel 3"
    assert_not_includes query, "Chapa nivel 2"
    assert_includes query, "Elemont MH"
    assert_includes later, "Chapa nivel 3"
    assert_not_includes later, "Chapa nivel 2"
    assert decision.performs_retrieval?
    assert applied["adjustments"].any? { |row| row["reason"] == "explicit_identifier_negation" }
    assert applied["adjustments"].none? { |row| row["reason"] == "correct_without_slot_negation" }
    assert_not Rag::ObservationCorrection.resolve(turn: turn).active?
  end

  test "an omitted negate is recovered for another current label" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.append_identifier!("Elemont MH", correlation_id: "seed", source: "user")
    episode.append_identifier!("Tablero norte", correlation_id: "seed", source: "user")
    episode_id = episode.episode_id
    turn = "Me equivoqué de etiqueta: estoy siguiendo Tablero sur, no Tablero norte."
    result = perceive(correct_payload([ assert_span("Tablero sur", "designator") ]), turn, episode: episode)
    decision = settle(episode, result, turn)
    query = Rag::QueryComposer.call(state: episode, turn: turn, perception: result, decision: decision)

    assert_equal "correct", result.move
    assert_equal "user", episode.identifiers.find { |item| item["value"] == "Tablero sur" }["source"]
    assert_equal "identifier", episode.rejected.find { |item| item["value"] == "Tablero norte" }["slot"]
    assert_includes episode.identifiers.pluck("value"), "Elemont MH"
    assert_not_includes episode.identifiers.pluck("value"), "Tablero norte"
    assert_equal episode_id, episode.episode_id
    assert_includes query, "Tablero sur"
    assert_not_includes query, "Tablero norte"
    assert decision.performs_retrieval?
    assert_not Rag::ObservationCorrection.resolve(turn: turn).active?
  end

  test "an omitted negate accepts a copula that is not an observation tail" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.append_identifier!("Bornera norte", correlation_id: "seed", source: "user")
    turn = "Sigo Bornera sur no es Bornera norte."
    result = perceive(correct_payload([ assert_span("Bornera sur") ]), turn, episode: episode)
    settle(episode, result, turn)

    assert_not Rag::ObservationCorrection.resolve(turn: turn).active?
    assert_equal "correct", result.move
    assert_equal "user", episode.identifiers.find { |item| item["value"] == "Bornera sur" }["source"]
    assert_equal "identifier", episode.rejected.find { |item| item["value"] == "Bornera norte" }["slot"]
  end

  test "a correct assert without an explicit identifier denial stays unclear" do
    episode = label_episode("Chapa nivel 2")
    turn = "Estoy siguiendo Chapa nivel 3."
    result = perceive(correct_payload([ assert_span("Chapa nivel 3", "designator") ]), turn, episode: episode)
    settle(episode, result, turn)

    assert_equal "unclear", result.move
    assert_equal "correction_target", result.clarification_target
    assert_empty result.identities
    assert_equal [ "Elemont MH", "Chapa nivel 2" ], episode.identifiers.pluck("value")
    assert_empty episode.rejected
  end

  test "an ambiguous identifier denial stays a clarification" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.append_identifier!("Tablero norte", correlation_id: "seed", source: "user")
    episode.append_identifier!("Tablero sur", correlation_id: "seed", source: "user")
    unnamed = "No, ese no. Estoy siguiendo Tablero este."
    both = "Estoy siguiendo Tablero este, no Tablero norte y no Tablero sur."
    contained = label_episode("nivel 2")
    contained.append_identifier!("Chapa nivel 2", correlation_id: "seed", source: "user")
    contained_turn = "Estoy siguiendo otra pieza, no nivel 2."

    [ [ episode, unnamed, "Tablero este" ], [ episode, both, "Tablero este" ] ].each do |stored, turn, asserted|
      fresh = Rag::ActiveEpisode.parse(stored.to_h, now: Time.current)
      result = perceive(correct_payload([ assert_span(asserted, "designator") ]), turn, episode: fresh)
      settle(fresh, result, turn)

      assert_equal "unclear", result.move, turn
      assert_equal "correction_target", result.clarification_target, turn
      assert_empty fresh.rejected, turn
      assert_equal [ "Tablero norte", "Tablero sur" ], fresh.identifiers.pluck("value"), turn
    end

    result = perceive(correct_payload([ assert_span("otra pieza", "designator") ]), contained_turn, episode: contained)
    settle(contained, result, contained_turn)

    assert_equal "unclear", result.move
    assert_equal "correction_target", result.clarification_target
    assert_includes contained.identifiers.pluck("value"), "nivel 2"
    assert_includes contained.identifiers.pluck("value"), "Chapa nivel 2"
    assert_empty contained.rejected
  end

  test "an omitted negate does not treat a longer token as the stored identifier" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.append_identifier!("VF5", correlation_id: "seed", source: "user")
    turn = "No es VF50, es OTIS."
    result = perceive(correct_payload([ assert_span("OTIS") ]), turn, episode: episode)
    settle(episode, result, turn)

    assert_equal "unclear", result.move
    assert_equal "correction_target", result.clarification_target
    assert_equal [ "VF5" ], episode.identifiers.pluck("value")
    assert_empty episode.rejected
  end

  test "the observed photocell correction replaces the stored state and keeps the job" do
    episode = fermator_door_episode
    episode_id = episode.episode_id
    focus_ids = [ 122 ]
    focus_uri = "s3://multimodal-source-destination/bulk_uploads/1/2026-08-31/VF5.pdf"
    turn = "Corrijo un dato: el LED de fotocélula está encendido, no apagado. Lo demás se mantiene."
    result = perceive(
      {
        "move" => "correct",
        "assertions" => [ { "span" => "el LED de fotocélula está encendido", "act" => "assert" } ],
        "observations" => [],
        "pending_resolution" => nil,
        "clarification_target" => nil
      },
      turn,
      episode: episode
    )
    decision = Rag::RoutePolicy.call(
      previous: episode, perception: result, focus_count: 1, turn: turn,
      focus_document_ids: focus_ids, focus_uris: [ focus_uri ]
    )
    Rag::WorkContextReducer.apply!(
      episode: episode, perception: result, decision: decision,
      turn: turn, correlation_id: "query:82df46a4-8104-4038-8f58-7c22a17a6099", now: Time.current
    )

    texts = episode.observations.pluck("text")
    assert_equal "correct", result.move
    assert_nil result.clarification_target
    assert_not_equal "clarify_first", decision.decision
    assert_not_equal "¿Qué dato del equipo quieres corregir?", decision.clarification.to_s
    assert_includes texts, "el LED de fotocélula está encendido"
    assert texts.none? { |text| text.match?(/apagado/i) }
    assert_includes texts, "la puerta empieza a cerrar y vuelve a abrirse sola"
    assert_includes texts, "no observo una obstrucción mecánica"
    assert_includes texts, "No he revisado la sensibilidad de reapertura"
    assert_equal episode_id, episode.episode_id
    assert_equal "Fermator", episode.fact("manufacturer")["value"]
    assert_equal [ "Fermator VF5+", "operador de puerta" ], episode.identifiers.pluck("value")
    assert_equal focus_ids, decision.focus_document_ids
    assert_equal [ focus_uri ], decision.focus_uris
    assert result.identities.none? { |item| item.kind == "identifier" }
    assert_nil episode.pending_question
  end

  test "a generic LED correction keeps the referent and the symptom inside the goal" do
    episode = fermator_door_episode
    symptom = "en funcionamiento normal la puerta empieza a cerrar y vuelve a abrirse sola"
    obstruction = "no observo una obstrucción mecánica"
    led = "LED de fotocélula está encendido"
    episode.clear_observations!
    [ symptom, led, obstruction ].each do |text|
      episode.append_observation!(text, correlation_id: "seed")
    end
    episode.assign_goal!("#{symptom} #{led} #{obstruction}", correlation_id: "seed")
    turn = "Corrijo solo un dato de la simulación: el LED está apagado, no encendido. SW4 sigue en OFF y lo demás se mantiene. ¿Qué cambia en tu orientación?"
    result = perceive(
      {
        "move" => "correct",
        "assertions" => [ { "span" => "el LED está apagado", "act" => "assert", "slot_hint" => "fault_code" } ],
        "observations" => [ "SW4 sigue en OFF y lo demás se mantiene" ],
        "pending_resolution" => nil,
        "clarification_target" => nil
      },
      turn,
      episode: episode
    )
    decision = Rag::RoutePolicy.call(
      previous: episode, perception: result, focus_count: 1, turn: turn,
      focus_document_ids: [ 122 ],
      focus_uris: [ "s3://multimodal-source-destination/bulk_uploads/1/2026-08-31/VF5.pdf" ]
    )
    Rag::WorkContextReducer.apply!(
      episode: episode, perception: result, decision: decision,
      turn: turn, correlation_id: "query:led", now: Time.current
    )

    texts = episode.observations.pluck("text")
    assert_equal "correct", result.move
    assert_includes texts, "LED de fotocélula está apagado"
    assert texts.none? { |text| text.match?(/encendido/i) }
    assert texts.none? { |text| text.match?(/\Ael LED está apagado\z/i) }
    assert_includes texts, symptom
    assert_includes texts, obstruction
    assert_includes episode.goal["text"], "vuelve a abrirse sola"
    assert_not_includes episode.goal["text"], "encendido"
    assert_not_includes episode.goal["text"], "apagado"
  end

  test "an explicit state correction that matches two observations asks which one" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.append_observation!("el sensor de puerta está apagado", correlation_id: "seed")
    episode.append_observation!("el indicador de piso está apagado", correlation_id: "seed")
    turn = "Corrijo un dato: está encendido, no apagado."
    result = perceive(
      {
        "move" => "correct",
        "assertions" => [ assert_span("está encendido") ],
        "observations" => [],
        "pending_resolution" => nil,
        "clarification_target" => nil
      },
      turn,
      episode: episode
    )
    decision = settle(episode, result, turn)

    assert_equal "unclear", result.move
    assert_equal "correction_target", result.clarification_target
    assert_equal "clarify_first", decision.decision
    assert_equal [ "el sensor de puerta está apagado", "el indicador de piso está apagado" ], episode.observations.pluck("text")
    assert_empty episode.identifiers
    assert_equal "correction_target", episode.pending_question["type"]
  end

  test "a named state correction replaces only the observation it identifies" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.append_observation!("el sensor de puerta está apagado", correlation_id: "seed")
    episode.append_observation!("el indicador de piso está apagado", correlation_id: "seed")
    turn = "Corrijo: el sensor de puerta está encendido, no apagado."
    result = perceive(
      {
        "move" => "correct",
        "assertions" => [ assert_span("el sensor de puerta está encendido") ],
        "observations" => [],
        "pending_resolution" => nil,
        "clarification_target" => nil
      },
      turn,
      episode: episode
    )
    settle(episode, result, turn)

    texts = episode.observations.pluck("text")
    assert_equal "correct", result.move
    assert_nil result.clarification_target
    assert_includes texts, "el sensor de puerta está encendido"
    assert_includes texts, "el indicador de piso está apagado"
    assert texts.none? { |text| text == "el sensor de puerta está apagado" }
    assert_empty episode.identifiers
  end

  test "an observation correction stays correct and keeps the replacement" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.append_observation!("detenida cerca de planta 1", correlation_id: "seed")
    turn = "Corrijo algo de antes: la cabina está detenida cerca de planta 2, no de planta 1."
    result = perceive(
      {
        "move" => "correct",
        "assertions" => [],
        "observations" => [ "detenida cerca de planta 2" ],
        "pending_resolution" => nil,
        "clarification_target" => nil
      },
      turn,
      episode: episode
    )
    settle(episode, result, turn)

    assert_equal "correct", result.move
    assert_nil result.clarification_target
    assert_equal [ "la cabina está detenida cerca de planta 2" ], result.observations
    texts = episode.observations.pluck("text")
    assert_includes texts, "la cabina está detenida cerca de planta 2"
    assert texts.none? { |text| text == "detenida cerca de planta 2" }
    assert texts.none? { |text| text.match?(/(?<![[:alnum:]])planta 1(?![[:alnum:]])/i) }
    assert_includes Rag::TurnInterpreter::PROMPT, "A correction of an observation keeps the replacement phrase"
    assert_not_includes Rag::TurnInterpreter::PROMPT, "A correction has empty observations."
  end

  test "the session 196 raw reading stores plant 2 and drops plant 1" do
    episode = plant_episode
    result = perceive(session_196_turn_13_raw, PLANT_CORRECTION, episode: episode)
    decision = settle(episode, result, PLANT_CORRECTION)
    explained = Rag::QueryComposer.explain(
      state: episode, turn: PLANT_CORRECTION, perception: result, decision: decision
    )

    assert_equal "correct", result.move
    assert_nil result.clarification_target
    assert_not_equal "clarify_first", decision.decision
    assert_not_equal "¿Qué dato del equipo quieres corregir?", decision.clarification.to_s
    assert_equal [ "la cabina está detenida cerca de planta 2" ], result.observations
    assert result.identities.none? { |item| item.span == "cerca de planta 2" }
    assert_includes episode.observations.pluck("text"), "la cabina está detenida cerca de planta 2"
    assert episode.observations.none? { |item| item["text"].match?(/(?<![[:alnum:]])planta 1(?![[:alnum:]])/i) }
    assert_includes episode.observations.pluck("text"), "El LED 7 está apagado"
    assert_equal "18", episode.fact("fault_code")["value"]
    assert_includes explained[:query], "planta 2"
    assert_includes explained[:query], "LED 7"
    assert_includes explained[:query], "código 18"
    assert_plant_correction_in_prompt(episode)
  end

  test "a full correction observation keeps its replacement after persistence" do
    episode = plant_episode
    episode.append_observation!("no hay personas dentro", correlation_id: "seed")
    raw = session_196_turn_13_raw.merge(
      "observations" => [ "la cabina está detenida cerca de planta 2, no de planta 1" ]
    )
    result = perceive(raw, PLANT_CORRECTION, episode: episode)
    decision = settle(episode, result, PLANT_CORRECTION)
    stored = Rag::ActiveEpisode.parse(episode.to_h, now: Time.current)
    query = Rag::QueryComposer.call(state: stored, turn: "¿Y ahora?", perception: nil, decision: decision)

    assert_equal [ "la cabina está detenida cerca de planta 2" ], result.observations
    assert_includes stored.observations.pluck("text"), "la cabina está detenida cerca de planta 2"
    assert_includes stored.observations.pluck("text"), "no hay personas dentro"
    assert stored.observations.none? { |item| item["text"].include?("planta 1") }
    assert_includes query, "planta 2"
    assert_not_includes query, "planta 1"
    assert_plant_correction_in_prompt(stored)
  end

  test "an observation correction with a different location noun keeps its qualifier" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.append_observation!("el carro queda junto al nivel 3 y está vacío", correlation_id: "seed")
    turn = "Corrijo: el carro queda junto al nivel 4, no del nivel 3."
    raw = {
      "move" => "correct",
      "assertions" => [],
      "observations" => [ "el carro queda junto al nivel 4, no del nivel 3" ],
      "pending_resolution" => nil,
      "clarification_target" => nil
    }
    result = perceive(raw, turn, episode: episode)
    settle(episode, result, turn)

    assert_equal [ "el carro queda junto al nivel 4" ], result.observations
    assert_includes episode.observations.pluck("text"), "el carro queda junto al nivel 4"
    assert_includes episode.observations.pluck("text"), "está vacío"
    assert episode.observations.none? { |item| item["text"].include?("nivel 3") }
  end

  test "a real identifier beside the recovered observation stays" do
    episode = plant_episode
    turn = "La placa dice Elemont MH. #{PLANT_CORRECTION}"
    raw = session_196_turn_13_raw.merge(
      "assertions" => [
        { "span" => "cerca de planta 2", "act" => "assert", "slot_hint" => nil },
        assert_span("Elemont MH")
      ]
    )
    result = perceive(raw, turn, episode: episode)
    settle(episode, result, turn)

    assert_equal "correct", result.move
    assert_nil result.clarification_target
    assert_includes episode.identifiers.pluck("value"), "Elemont MH"
    assert episode.identifiers.none? { |item| item["value"] == "cerca de planta 2" }
    assert_includes episode.observations.pluck("text"), "la cabina está detenida cerca de planta 2"
    assert episode.observations.none? { |item| item["text"].match?(/(?<![[:alnum:]])planta 1(?![[:alnum:]])/i) }
    assert_includes episode.observations.pluck("text"), "El LED 7 está apagado"
  end

  test "a catalog controller named inside the plant correction stays a fact" do
    episode = plant_episode
    turn = "Corrijo algo de antes: la cabina NICE3000 está detenida cerca de planta 2, no de planta 1."
    raw = session_196_turn_13_raw.merge(
      "assertions" => [
        { "span" => "cerca de planta 2", "act" => "assert", "slot_hint" => nil },
        assert_span("NICE3000", "controller")
      ]
    )
    result = perceive(raw, turn, episode: episode)
    decision = settle(episode, result, turn)
    explained = Rag::QueryComposer.explain(
      state: episode, turn: turn, perception: result, decision: decision
    )

    assert_equal "correct", result.move
    assert_nil result.clarification_target
    assert_not_equal "clarify_first", decision.decision
    assert_equal "NICE3000", result.facts.find { |item| item.slot == "controller" }&.value
    assert_equal "user", episode.fact("controller")["source"]
    assert_equal "catalog", episode.fact("manufacturer")["source"]
    assert_equal "NICE3000", episode.fact("controller")["value"]
    assert_equal "MONARCH", episode.fact("manufacturer")["value"]
    assert_includes episode.observations.pluck("text"), "la cabina NICE3000 está detenida cerca de planta 2"
    assert episode.observations.none? { |item| item["text"].match?(/(?<![[:alnum:]])planta 1(?![[:alnum:]])/i) }
    assert_includes episode.observations.pluck("text"), "El LED 7 está apagado"
    assert_equal "18", episode.fact("fault_code")["value"]
    assert_includes explained[:query], "NICE3000"
    assert_includes explained[:query], "MONARCH"
    assert_includes explained[:query], "planta 2"
    assert_catalog_fact_in_prompt(episode)
  end

  test "an explicit code replacement stays a correction when the model asks which datum" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.append_observation!("El display muestra código 8", correlation_id: "seed")
    episode.append_identifier!("código 8", correlation_id: "seed")
    turn = "No, leí mal: era código 18, no 8."
    result = perceive(
      {
        "move" => "unclear",
        "assertions" => [],
        "observations" => [],
        "pending_resolution" => nil,
        "clarification_target" => "correction_target"
      },
      turn,
      episode: episode
    )
    decision = settle(episode, result, turn)

    assert_equal "correct", result.move
    assert_nil result.clarification_target
    assert_equal "18", episode.fact("fault_code")["value"]
    assert_includes episode.rejected.pluck("value"), "8"
    assert episode.observations.none? { |row| row["text"].match?(/(?<![[:alnum:]])8(?![[:alnum:]])/) }
    assert episode.identifiers.none? { |row| row["value"].to_s.match?(/c[oó]digo\s+8/i) }
    assert_not_equal "clarify_first", decision.decision
  end

  test "a code correction keeps another check from the same turn" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.append_observation!("El LED 8 está apagado", correlation_id: "seed")
    episode.append_identifier!("Elemont MH", correlation_id: "seed")
    turn = "Era código 18, no 8. La guía no tiene obstrucción."
    result = perceive(
      {
        "move" => "unclear",
        "assertions" => [],
        "observations" => [],
        "pending_resolution" => nil,
        "clarification_target" => "correction_target"
      },
      turn,
      episode: episode
    )
    settle(episode, result, turn)

    assert_equal "correct", result.move
    assert_includes result.observations, "La guía no tiene obstrucción"
    assert_equal "18", episode.fact("fault_code")["value"]
    assert_includes episode.rejected.pluck("value"), "8"
    assert_includes episode.observations.pluck("text"), "La guía no tiene obstrucción"
    assert_includes episode.observations.pluck("text"), "El LED 8 está apagado"
    assert_includes episode.identifiers.pluck("value"), "Elemont MH"
    assert_includes Rag::TurnInterpreter::PROMPT, "The reported fault and what the technician sees or does not see are observations, not identifiers and not checks."
    assert_includes Rag::TurnInterpreter::PROMPT, "Keep every other symptom in that same turn as an observation."
    assert_not_includes Rag::TurnInterpreter::PROMPT, "has empty observations"
  end

  test "a phrase contained in another keeps the added condition without a duplicate" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    turn = "Era código 18, no 8. La guía no tiene obstrucción, pero el rodillo está trabado."
    result = perceive(
      {
        "move" => "unclear",
        "assertions" => [],
        "observations" => [ "La guía no tiene obstrucción" ],
        "pending_resolution" => nil,
        "clarification_target" => "correction_target"
      },
      turn,
      episode: episode
    )

    assert_equal [ "La guía no tiene obstrucción, pero el rodillo está trabado" ], result.observations
  end

  test "two checks that do not contain each other both stay" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    turn = "Era código 18, no 8. La guía no tiene obstrucción. El rodillo está trabado."
    result = perceive(
      {
        "move" => "unclear",
        "assertions" => [],
        "observations" => [ "La guía no tiene obstrucción" ],
        "pending_resolution" => nil,
        "clarification_target" => "correction_target"
      },
      turn,
      episode: episode
    )

    assert_equal [ "La guía no tiene obstrucción", "El rodillo está trabado" ], result.observations
  end

  # Otis case 29 T5, run 20261120T121417Z: both declared checks came with a
  # result that summarizes the turn instead of copying it.
  T5_TURN = "La hoja se trababa antes de completar el cierre . Encontré residuos en la guía y los retire . " \
    "Después la puerta cerró por completo y el 0102 no.volvio a registrarse durante la.prueba . No llegamos a verificar DCL ni DFC"

  def t5_checks(result_for_done:, result_for_pending:)
    {
      "move" => "report", "assertions" => [], "pending_resolution" => nil, "clarification_target" => nil,
      "observations" => [ "La hoja se trababa antes de completar el cierre" ],
      "checks" => [
        { "subject" => "Encontré residuos en la guía y los retire", "status" => "done", "result" => result_for_done },
        { "subject" => "No llegamos a verificar DCL ni DFC", "status" => "not_done", "result" => result_for_pending }
      ]
    }
  end

  # Live 20261120T201453Z T5: the interpreter reported the maneuver and left
  # out «No llegamos a verificar DCL ni DFC». The span is the check.
  test "a not-done declaration the interpreter omitted is kept from the turn with the flag on" do
    tool = {
      "move" => "answer_pending", "assertions" => [], "pending_resolution" => "value", "clarification_target" => nil,
      "observations" => [ "La hoja se trababa antes de completar el cierre" ]
    }
    result = perceive(tool, T5_TURN)

    assert_equal [ "No llegamos a verificar DCL ni DFC" ], result.checks.pluck("subject")
    assert_equal [ "not_done" ], result.checks.pluck("status")
    result = perceive(tool, T5_TURN)
    assert_equal [ "No llegamos a verificar DCL ni DFC" ], result.checks.pluck("subject")
    assert_equal [ "not_done" ], result.checks.pluck("status")
  end

  # Otis 29 T5, 20261127T170740Z: «No llegamos a verificar DCL ni DFC» came
  # back as a done check whose result was the same span.
  test "a subject that declares the verification not done is never stored as done, only with the flag on" do
    tool = t5_checks(result_for_done: nil, result_for_pending: nil)
    tool["checks"] = [
      { "subject" => "No llegamos a verificar DCL ni DFC", "status" => "done", "result" => "No llegamos a verificar DCL ni DFC" },
      { "subject" => "Encontré residuos en la guía y los retire", "status" => "done", "result" => nil }
    ]
    result = perceive(tool, T5_TURN)

    assert_equal [ "No llegamos a verificar DCL ni DFC", "Encontré residuos en la guía y los retire" ], result.checks.pluck("subject")
    assert_equal %w[not_done done], result.checks.pluck("status")
    assert_equal [ nil, nil ], result.checks.pluck("result")
    assert_equal %w[not_done done], perceive(tool, T5_TURN).checks.pluck("status")
  end

  test "a check whose result is not a span of the turn keeps its declaration with the flag on" do
    result = perceive(
      t5_checks(result_for_done: "Residuos en la guía encontrados y retirados", result_for_pending: "DCL y DFC no verificados"),
      T5_TURN
    )

    assert_equal [ "Encontré residuos en la guía y los retire", "No llegamos a verificar DCL ni DFC" ], result.checks.pluck("subject")
    assert_equal %w[done not_done], result.checks.pluck("status")
    assert_equal [ nil, nil ], result.checks.pluck("result")
    assert_equal %w[checks[0].result checks[1].result], result.field_rejections.pluck("field"), "the invented result is still reported"
  end

  test "a check whose result is not a span of the turn keeps its declaration when FIELD_CHECK_OUTCOME is false" do
    result = perceive(
      t5_checks(result_for_done: "Residuos en la guía encontrados y retirados", result_for_pending: "DCL y DFC no verificados"),
      T5_TURN
    )

    assert_equal [ "Encontré residuos en la guía y los retire", "No llegamos a verificar DCL ni DFC" ], result.checks.pluck("subject")
    assert_equal %w[done not_done], result.checks.pluck("status")
    assert_equal [ nil, nil ], result.checks.pluck("result")
  end

  test "a literal result is kept as typed and a subject that is not in the turn is still dropped with the flag on" do
    raw = t5_checks(result_for_done: "la puerta cerró por completo", result_for_pending: nil)
    raw["checks"] << { "subject" => "Medí el voltaje del freno", "status" => "done", "result" => "24 V" }
    result = perceive(raw, T5_TURN)

    assert_equal [ "la puerta cerró por completo", nil ], result.checks.pluck("result")
    assert_equal 2, result.checks.size, "a subject the technician never said is not stored"
    assert_equal [ "checks[2]" ], result.field_rejections.pluck("field")
  end

  test "an explicit observation replacement survives a correction_target reading" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.append_observation!("detenida cerca de planta 1", correlation_id: "seed")
    turn = "Corrijo algo de antes: la cabina está detenida cerca de planta 2, no de planta 1."
    result = perceive(
      {
        "move" => "unclear",
        "assertions" => [],
        "observations" => [],
        "pending_resolution" => nil,
        "clarification_target" => "correction_target"
      },
      turn,
      episode: episode
    )
    settle(episode, result, turn)

    assert_equal "correct", result.move
    assert_nil result.clarification_target
    texts = episode.observations.pluck("text")
    assert_includes texts, "la cabina está detenida cerca de planta 2"
    assert texts.none? { |text| text.match?(/(?<![[:alnum:]])planta 1(?![[:alnum:]])/i) }
  end

  test "a short multi-word symptom is kept and a lone technical token is not" do
    symptoms = perceive(
      observation_report([ "no abre", "no frena", "se traba" ]),
      "el freno no abre, no frena y se traba"
    )
    more = perceive(
      observation_report([ "no parte", "no nivela", "no arranca" ]),
      "el equipo no parte, no nivela y no arranca"
    )
    tokens = perceive(
      observation_report([ "E51", "NICE3000", "Elemont" ]),
      "veo E51 NICE3000 y Elemont"
    )
    code = perceive(observation_report([ "Q2" ]), "¿Qué es Q2?")
    missing = perceive(observation_report([ "no cierra" ]), "el freno falla")

    assert_equal [ "no abre", "no frena", "se traba" ], symptoms.observations
    assert_empty symptoms.field_rejections
    assert_equal [ "no parte", "no nivela", "no arranca" ], more.observations
    assert_empty tokens.observations
    assert_equal %w[not_symptom not_symptom not_symptom], tokens.field_rejections.pluck("reason")
    assert_empty code.observations
    assert_equal [ "not_symptom" ], code.field_rejections.pluck("reason")
    assert_empty missing.observations
    assert_equal [ "not_literal" ], missing.field_rejections.pluck("reason")
  end

  test "span validation uses the same truncated turn history persists" do
    body = ("A" * (ConversationSession::MAX_MSG_LENGTH - 20)) + " KEEP " + ("B" * 80) + " ABC900"
    truncated = Rag::TurnText.truncate(body)

    assert_equal body.truncate(ConversationSession::MAX_MSG_LENGTH), truncated
    assert_equal ConversationSession::MAX_MSG_LENGTH, truncated.length
    assert truncated.end_with?("...")
    assert_not_includes truncated, "ABC900"
    assert_includes truncated, "KEEP"

    kept = perceive(report([ assert_span("KEEP") ]), body)
    dropped = perceive(report([ assert_span("ABC900") ]), body)

    assert_equal "identifier", kept.identities.first.kind
    assert_empty dropped.identities
    assert_equal "not_literal", dropped.field_rejections.first["reason"]
  end

  test "the eval fixture names the critical journeys" do
    cases = YAML.safe_load_file(Rails.root.join("test/fixtures/files/field_companion/turn_interpreter_eval.yml"))
    ids = cases.pluck("id")

    assert_includes ids, "q2_carry_identity"
    assert_includes ids, "pending_custom_identity"
    assert_includes ids, "tenant_private_designator"
    assert_includes ids, "meta_photo_offer"
    assert_includes ids, "meta_greeting"
    assert_includes ids, "report_door"
    assert_includes ids, "new_work_drive"
    assert_includes ids, "mixed_photo_symptom"
    assert_includes ids, "mixed_display_code"
    %w[vis_1 vis_2 vis_3 vis_4 amb_1 amb_2 amb_2b amb_3].each do |id|
      assert_includes ids, id
    end
    assert_equal 31, cases.size
    assert cases.all? { |row| row["origin"].present? && row["expected"].is_a?(Hash) }
    assert cases.all? { |row| row["turn"].present? || row["turns"].present? }
  end

  test "ask delegates perception and the deploy template uses the owner default" do
    source = Rails.root.join("app/controllers/rag_controller.rb").read
    concern = Rails.root.join("app/controllers/concerns/rag_query_concern.rb").read

    assert_not_includes source, "TurnPerception"
    assert_not_includes concern, "TurnPerception"
    # config/deploy.yml is gitignored operator state. The tracked contract is the example.
    assert_no_match(/^\s*HAIKU_QUERY_ANALYSIS_MODE:/, Rails.root.join("config/deploy.yml.example").read)
  end

  test "a missing clarification target invalidates the perception" do
    result = perceive(
      { "move" => "report", "assertions" => [], "observations" => [], "pending_resolution" => nil },
      "hola"
    )

    assert_not result.valid
    assert_equal "invalid_schema", result.invalid_reason
  end

  test "unclear without a target is invalid and a target on another move is invalid" do
    missing = perceive(
      { "move" => "unclear", "assertions" => [], "observations" => [], "pending_resolution" => nil, "clarification_target" => nil },
      "No, ese era el otro"
    )
    extra = perceive(
      { "move" => "report", "assertions" => [], "observations" => [], "pending_resolution" => nil, "clarification_target" => "work_relation" },
      "No, ese era el otro"
    )

    assert_not missing.valid
    assert_not extra.valid
  end

  test "a thin new work stays new work only while a work relation question is open" do
    episode = Rag::ActiveEpisode.open(correlation_id: "query:1", now: Time.current)
    episode.assign_goal!("la puerta no cierra", correlation_id: "query:1")
    raw = {
      "move" => "new_work",
      "assertions" => [],
      "observations" => [],
      "pending_resolution" => nil,
      "clarification_target" => nil
    }

    downgraded = perceive(raw, "Es otro ascensor", episode: episode)
    assert_equal "follow_up", downgraded.move

    episode.pending_question = { "type" => "work_relation" }
    kept = perceive(raw, "Es otro ascensor", episode: episode)
    assert_equal "new_work", kept.move
    assert_not kept.technical_payload?
  end

  # live cand2 CEA-T6: the interpreter opened a new job on the shoe coil.
  test "another symptom on a component of the open job stays in that job" do
    episode = Rag::ActiveEpisode.open(correlation_id: "query:1", now: Time.current)
    episode.assign_goal!("La puerta de piso no traba.", correlation_id: "query:1")
    episode.append_observation!("No hay contactos que cierren por el patín retráctil", correlation_id: "query:4")
    turn = "La bobina del patín retráctil mete interferencia. ¿Qué hay que instalar en paralelo con esa bobina?"
    raw = ->(text) {
      { "move" => "new_work", "assertions" => [], "observations" => [ text[/\A[^.]+\./] ],
        "pending_resolution" => nil, "clarification_target" => nil }
    }

    result = nil
    events = Rag::ValidationCapture.capture { result = perceive(raw.call(turn), turn, episode: episode) }
    applied = events.find { |row| row["kind"] == "perception_applied" }
    assert_equal "follow_up", result.move
    assert applied["adjustments"].any? { |row| row["reason"] == "new_work_on_open_job_component" }

    other = "En otro ascensor la bobina del patín retráctil mete interferencia."
    assert_equal "new_work", perceive(raw.call(other), other, episode: episode).move
    unrelated = "El variador no arranca. ¿Qué reviso?"
    assert_equal "new_work", perceive(raw.call(unrelated), unrelated, episode: episode).move
    episode.pending_question = { "type" => "work_relation" }
    assert_equal "new_work", perceive(raw.call(turn), turn, episode: episode).move
  end

  # live w1 guion 3 T3: «el ruido sigue» opened a new episode and dropped the
  # KP-VS reading, the plate and the identity of the open job.
  test "a turn that says the open job's state continues stays in that job" do
    episode = Rag::ActiveEpisode.open(correlation_id: "query:1", now: Time.current)
    episode.assign_goal!("En viaje se oye fuerte el motor de tracción", correlation_id: "query:1")
    episode.append_observation!("Ingeniería leyó KP-VS en 2,5", correlation_id: "query:2")
    turn = "No hemos cambiado nada y el ruido sigue. ¿Le digo a Ingeniería que lo deje en 3,5?"
    raw = ->(text) {
      { "move" => "new_work", "assertions" => [], "observations" => [ text[/el ruido sigue|ruido sigue|variador no arranca/] ],
        "pending_resolution" => nil, "clarification_target" => nil }
    }

    result = nil
    events = Rag::ValidationCapture.capture { result = perceive(raw.call(turn), turn, episode: episode) }
    applied = events.find { |row| row["kind"] == "perception_applied" }
    assert_equal "follow_up", result.move
    assert applied["adjustments"].any? { |row| row["reason"] == "new_work_on_open_job_persistence" }

    other = "En otro ascensor el ruido sigue."
    assert_equal "new_work", perceive(raw.call(other), other, episode: episode).move
    fresh = "El variador no arranca. ¿Qué reviso?"
    assert_equal "new_work", perceive(raw.call(fresh), fresh, episode: episode).move
    episode.pending_question = { "type" => "work_relation" }
    assert_equal "new_work", perceive(raw.call(turn), turn, episode: episode).move
  end

  test "ruby does not reclassify a photo offer or a greeting" do
    source = Rails.root.join("app/services/rag/turn_perception.rb").read
    assert_not_includes source, "EQUIPMENT_SYMPTOM_RE"
    assert_not_includes source, "ASSISTANT_NEED_RE"
    assert_not_includes source, "GREETING_RE"
    assert_not_includes source, "def greeting_turn?"
    assert_not_includes source, "def assistant_need_turn?"

    episode = Rag::ActiveEpisode.open(correlation_id: "query:photo", now: Time.current)
    episode.assign_goal!("no nivela en planta 3", correlation_id: "query:photo")
    turn = "¿te sirve si te mando otra foto?"
    offered = perceive(
      {
        "move" => "new_work",
        "assertions" => [],
        "observations" => [ turn ],
        "pending_resolution" => nil,
        "clarification_target" => nil
      },
      turn,
      episode: episode
    )
    assert_equal "new_work", offered.move
    assert_equal [ turn ], offered.observations

    meta = perceive(
      {
        "move" => "meta",
        "assertions" => [],
        "observations" => [],
        "pending_resolution" => nil,
        "clarification_target" => nil
      },
      turn,
      episode: episode
    )
    decision = settle(episode, meta, turn)
    assert_equal "meta", meta.move
    assert_equal "meta", decision.decision
    assert_equal "no nivela en planta 3", episode.goal["text"]
  end

  test "a technical report payload stays a report" do
    result = perceive(observation_report([ "la puerta no cierra" ]), "la puerta no cierra")

    assert_equal "report", result.move
    assert_equal [ "la puerta no cierra" ], result.observations
  end

  private

  PLANT_CORRECTION = "Corrijo algo de antes: la cabina está detenida cerca de planta 2, no de planta 1."

  def session_196_turn_13_raw
    {
      "move" => "correct",
      "assertions" => [ { "span" => "cerca de planta 2", "act" => "assert", "slot_hint" => nil } ],
      "observations" => [],
      "pending_resolution" => nil,
      "clarification_target" => nil
    }
  end

  def fermator_door_episode
    episode = Rag::ActiveEpisode.open(
      correlation_id: "query:717a8c06-e9d8-4697-b7d0-217232312ad3", now: Time.current
    )
    episode.write_fact!(
      "manufacturer", status: "known", value: "Fermator", source: "user",
      correlation_id: "query:717a8c06-e9d8-4697-b7d0-217232312ad3", at: Time.current.iso8601
    )
    episode.append_identifier!(
      "Fermator VF5+", correlation_id: "query:717a8c06-e9d8-4697-b7d0-217232312ad3", source: "user"
    )
    episode.append_identifier!(
      "operador de puerta", correlation_id: "query:717a8c06-e9d8-4697-b7d0-217232312ad3", source: "user"
    )
    episode.assign_goal!(
      "la puerta empieza a cerrar y vuelve a abrirse sola",
      correlation_id: "query:717a8c06-e9d8-4697-b7d0-217232312ad3"
    )
    [
      "la puerta empieza a cerrar y vuelve a abrirse sola",
      "el LED de fotocélula está apagado",
      "no observo una obstrucción mecánica",
      "No he revisado la sensibilidad de reapertura"
    ].each do |text|
      episode.append_observation!(text, correlation_id: "query:decbf774-95b3-4959-a9a7-ff72789c7c18")
    end
    episode
  end

  def plant_episode
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.write_fact!(
      "fault_code", status: "known", value: "18", source: "user",
      correlation_id: "seed", at: Time.current.iso8601
    )
    episode.append_observation!("La cabina está detenida cerca de planta 1", correlation_id: "seed")
    episode.append_observation!("El LED 7 está apagado", correlation_id: "seed")
    episode
  end

  def assert_plant_correction_in_prompt(episode)
    session = ConversationSession.create!(
      identifier: "web:plant_#{SecureRandom.hex(3)}",
      channel: "web",
      expires_at: 30.days.from_now,
      active_episode: episode.to_h
    )
    keys = %w[FIELD_COMPANION_EPISODE_ENABLED FIELD_COMPANION_TURN_ENABLED]
    previous = keys.index_with { |key| ENV[key] }
    ENV["FIELD_COMPANION_EPISODE_ENABLED"] = "true"
    ENV["FIELD_COMPANION_TURN_ENABLED"] = "true"
    block = SessionContextBuilder.field_problem_block(session)
    context = SessionContextBuilder.build(session)
    prompt = BedrockRagService.new(account: @owner).build_complete_optimized_config(
      question: PLANT_CORRECTION,
      response_locale: :es,
      session_context: context,
      output_channel: :web
    ).dig(:generation_configuration, :prompt_template, :text_prompt_template)

    assert_includes block, "planta 2"
    assert_not_includes block, "planta 1"
    assert_includes prompt, block
  ensure
    previous&.each { |key, old| old.nil? ? ENV.delete(key) : ENV[key] = old }
  end

  def assert_catalog_fact_in_prompt(episode)
    session = ConversationSession.create!(
      identifier: "web:plant_#{SecureRandom.hex(3)}",
      channel: "web",
      expires_at: 30.days.from_now,
      active_episode: episode.to_h
    )
    keys = %w[FIELD_COMPANION_EPISODE_ENABLED FIELD_COMPANION_TURN_ENABLED]
    previous = keys.index_with { |key| ENV[key] }
    ENV["FIELD_COMPANION_EPISODE_ENABLED"] = "true"
    ENV["FIELD_COMPANION_TURN_ENABLED"] = "true"
    block = SessionContextBuilder.field_problem_block(session)
    context = SessionContextBuilder.build(session)
    prompt = BedrockRagService.new(account: @owner).build_complete_optimized_config(
      question: "la cabina NICE3000 está detenida cerca de planta 2",
      response_locale: :es,
      session_context: context,
      output_channel: :web
    ).dig(:generation_configuration, :prompt_template, :text_prompt_template)

    assert_includes block, "Controller: NICE3000 (technician)"
    assert_includes block, "Manufacturer: MONARCH (catalog)"
    assert_includes block, "planta 2"
    assert_not_includes block, "planta 1"
    assert_includes prompt, block
  ensure
    previous&.each { |key, old| old.nil? ? ENV.delete(key) : ENV[key] = old }
  end

  DOOR_TURN = "Elemont MH con placa CEA15; la puerta 1 no termina de cerrar y el imán no magnetiza. ¿Qué reviso?"
  DOOR_DISPLAY = "Elemont Montacargas Hidraulico Modelo MH"

  test "the session 196 reading of Elemont MH records the brand and keeps the span" do
    catalog = equipment_catalog([
      equipment_row(brand: "Elemont", designators: [ "MH" ], display_name: DOOR_DISPLAY)
    ])
    result = perceive_with(catalog, door_turn_raw, DOOR_TURN)
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    decision = settle(episode, result, DOOR_TURN)
    explained = Rag::QueryComposer.explain(state: episode, turn: DOOR_TURN, perception: result, decision: decision)
    identity = Rag::EquipmentIdentity.from_episode(episode)

    fact = result.facts.find { |item| item.slot == "manufacturer" }
    assert_equal "Elemont", fact.value
    assert_equal "user", fact.source
    assert_equal "Elemont MH", fact.span
    assert result.identifiers.any? { |item| item.value == "Elemont MH" }
    assert result.catalog_disagreements.none? { |row| row["span"] == "Elemont MH" }
    assert result.facts.none? { |item| item.value == "CEA15+" }
    assert_equal "Elemont", episode.fact("manufacturer")["value"]
    assert_equal "user", episode.fact("manufacturer")["source"]
    assert_includes episode.identifiers.pluck("value"), "Elemont MH"
    assert_includes episode.identifiers.pluck("value"), "CEA15"
    assert identity.known?
    assert_nil Rag::DocumentIdentityScope.applicability_mode(identity)
    assert_equal "ready", decision.decision
    assert_nil decision.clarification
    assert_not_includes explained[:query], DOOR_DISPLAY
    assert_not_includes explained[:query], "CEA15+"
    assert_includes field_problem(episode), "Manufacturer: Elemont (technician)"
  end

  test "a declared compound model survives spacing from dictation without collapsing different variants" do
    models = %w[Comfort Premier].map { |variant| { "value" => "GeN2 #{variant}", "type" => "model" } }
    catalog = equipment_catalog([ equipment_row(brand: "Otis", designators: models) ])

    [ "Otis GeN2 Comfort", "Otis Gen 2 Comfort", "Otis Gen 2 Premier" ].each do |label|
      turn = "Estoy revisando un #{label}. El indicador parpadea."
      raw = report([ assert_span(label) ])
      episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
      settle(episode, perceive_with(catalog, raw, turn), turn)

      assert_equal "Otis", episode.fact("manufacturer")["value"]
      assert_equal "GeN2 #{label.split.last}", episode.fact("model")["value"]
      assert_equal "user", episode.fact("model")["source"]
    end
    assert_nil catalog.resolve_compound_brand("Otis Gen 2")
    assert_nil catalog.resolve_compound_brand("Otis Gen 2+ Comfort")
  end

  test "an observation that names the equipment does not store the floor or the indicator" do
    catalog = equipment_catalog([
      equipment_row(brand: "Elemont", designators: [ "MH" ], display_name: DOOR_DISPLAY),
      equipment_row(
        brand: "MONARCH",
        designators: [ { "value" => "NICE3000", "type" => "controller" } ]
      ),
      equipment_row(
        brand: "Controles S.A.",
        designators: [ { "value" => "CEA15+", "type" => "controller" } ]
      )
    ])
    turn = "El Elemont MH con placa CEA15 y controlador NICE3000 no cierra y se oye un clic. planta 2. LED 7 apagado."
    raw = {
      "move" => "report",
      "assertions" => [
        assert_span("Elemont MH"),
        assert_span("CEA15"),
        assert_span("NICE3000"),
        assert_span("clic"),
        assert_span("planta 2"),
        assert_span("LED 7 apagado")
      ],
      "observations" => [
        "El Elemont MH con placa CEA15 y controlador NICE3000 no cierra y se oye un clic",
        "planta 2",
        "LED 7 apagado"
      ],
      "pending_resolution" => nil,
      "clarification_target" => nil
    }
    result = perceive_with(catalog, raw, turn)
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    settle(episode, result, turn)

    assert_equal "Elemont", episode.fact("manufacturer")["value"]
    assert_equal "user", episode.fact("manufacturer")["source"]
    assert_equal "NICE3000", episode.fact("controller")["value"]
    assert_equal "user", episode.fact("controller")["source"]
    assert_not_equal "CEA15+", episode.fact("controller")["value"]
    assert_nil episode.fact("model")
    assert_equal [ "Elemont MH", "CEA15" ], episode.identifiers.pluck("value")
    assert_includes episode.observations.pluck("text"), "planta 2"
    assert_includes episode.observations.pluck("text"), "LED 7 apagado"
    assert episode.observations.any? { |item| item["text"].include?("clic") }
    assert_empty result.ambiguities
    assert Rag::EquipmentIdentity.from_episode(episode).known?
  end

  test "Elemont CEA15 keeps the written designator and does not become CEA15+" do
    catalog = equipment_catalog([
      equipment_row(brand: "Elemont", designators: [ "MH" ]),
      equipment_row(brand: "Controles S.A.", designators: [ { "value" => "CEA15+", "type" => "controller" } ])
    ])
    result = perceive_with(catalog, report([ assert_span("Elemont CEA15", "manufacturer") ]), "Elemont CEA15")

    manufacturer = result.facts.find { |item| item.slot == "manufacturer" }
    assert_equal "Elemont", manufacturer.value
    assert_equal "user", manufacturer.source
    assert_equal [ "CEA15" ], result.identifiers.map(&:value)
    assert result.facts.none? { |item| item.slot == "controller" }
    assert result.identities.none? { |item| item.value == "CEA15+" }
  end

  test "an ambiguous brand in a compound span writes no manufacturer" do
    catalog = equipment_catalog([
      equipment_row(brand: "Elemont", designators: [ "MH" ]),
      equipment_row(brand: "Élemont", designators: [ "MH" ])
    ])
    result = perceive_with(catalog, report([ assert_span("Elemont MH", "manufacturer") ]), "Elemont MH")

    assert_empty result.facts
    assert_equal [ "identifier" ], result.identities.map(&:kind)
  end

  test "two entries with the same brand and designator write no manufacturer" do
    catalog = equipment_catalog([
      equipment_row(brand: "Elemont", designators: [ "MH" ]),
      equipment_row(brand: "Elemont", designators: [ "MH" ])
    ])
    result = perceive_with(catalog, report([ assert_span("Elemont MH", "manufacturer") ]), "Elemont MH")

    assert_empty result.facts
    assert_equal [ "identifier" ], result.identities.map(&:kind)
  end

  test "a compound brand from another tenant stays an identifier" do
    catalog = equipment_catalog([ equipment_row(brand: "Elemont", designators: [ "MH" ]) ])
    result = perceive_with(catalog, report([ assert_span("Elemont MH", "manufacturer") ]), "Elemont MH", viewer: @other)

    assert_empty result.facts
    assert_equal [ "identifier" ], result.identities.map(&:kind)
  end

  test "negating Elemont MH removes that manufacturer and the span" do
    catalog = equipment_catalog([ equipment_row(brand: "Elemont", designators: [ "MH" ]) ])
    episode = fact_episode("manufacturer", "Elemont", source: "catalog")
    episode.append_identifier!("Elemont MH", correlation_id: "seed")
    result = perceive_with(
      catalog,
      correct_payload([ negate_span("Elemont MH") ]),
      "No, no es Elemont MH.",
      episode: episode
    )
    settle(episode, result, "No, no es Elemont MH.")

    assert_equal "correct", result.move
    assert_nil episode.fact("manufacturer")
    assert_not_includes episode.identifiers.pluck("value"), "Elemont MH"
    assert_includes episode.rejected.pluck("value"), "Elemont"
  end

  test "negating Elemont MH leaves a different stored manufacturer" do
    catalog = equipment_catalog([ equipment_row(brand: "Elemont", designators: [ "MH" ]) ])
    episode = fact_episode("manufacturer", "KONE")
    episode.append_identifier!("Elemont MH", correlation_id: "seed")
    result = perceive_with(
      catalog,
      correct_payload([ negate_span("Elemont MH") ]),
      "No, no es Elemont MH.",
      episode: episode
    )
    settle(episode, result, "No, no es Elemont MH.")

    assert_equal "KONE", episode.fact("manufacturer")["value"]
    assert_not_includes episode.identifiers.pluck("value"), "Elemont MH"
  end

  test "Elemont MH keeps the written designator and does not become MH+" do
    catalog = equipment_catalog([
      equipment_row(brand: "Elemont", designators: [ "MH+" ], display_name: DOOR_DISPLAY)
    ])
    result = perceive_with(catalog, report([ assert_span("Elemont MH", "manufacturer") ]), "Elemont MH")

    manufacturer = result.facts.find { |item| item.slot == "manufacturer" }
    assert_equal "Elemont", manufacturer.value
    assert_equal "user", manufacturer.source
    assert_equal [ "MH" ], result.identifiers.map(&:value)
    assert result.facts.none? { |item| item.slot == "controller" }
    assert result.identities.none? { |item| item.value == "MH+" }
  end

  test "Elemont MH+ resolves that same confirmed entry" do
    catalog = equipment_catalog([
      equipment_row(brand: "Elemont", designators: [ "MH+" ], display_name: DOOR_DISPLAY)
    ])
    result = perceive_with(catalog, report([ assert_span("Elemont MH+", "manufacturer") ]), "Elemont MH+")
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    settle(episode, result, "Elemont MH+")

    fact = result.facts.find { |item| item.slot == "manufacturer" }
    assert_equal "Elemont", fact.value
    assert_equal "user", fact.source
    assert_equal "Elemont MH+", fact.span
    assert result.identifiers.any? { |item| item.value == "Elemont MH+" }
    assert_equal "Elemont", episode.fact("manufacturer")["value"]
    assert_equal "user", episode.fact("manufacturer")["source"]
    assert Rag::EquipmentIdentity.from_episode(episode).known?
  end

  test "a role word does not hide one brand and designator window" do
    catalog = equipment_catalog([
      equipment_row(brand: "Norte", designators: [ "QX7+" ])
    ])
    turn = "Estoy con un operador Norte QX7+"
    result = perceive_with(catalog, report([ assert_span("operador Norte QX7+", "manufacturer") ]), turn)
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    settle(episode, result, turn)

    assert_equal "Norte", episode.fact("manufacturer")["value"]
    assert_equal "user", episode.fact("manufacturer")["source"]
    assert_equal [ "Norte QX7+" ], episode.identifiers.pluck("value")
    assert_equal "operador Norte QX7+", result.facts.find { |item| item.slot == "manufacturer" }.span
    assert Rag::EquipmentIdentity.from_episode(episode).known?
  end

  test "two brand and designator pairs in one span write no manufacturer" do
    catalog = equipment_catalog([
      equipment_row(brand: "Norte", designators: [ "QX7+" ]),
      equipment_row(brand: "Sur", designators: [ "QX7+" ])
    ])
    turn = "operador Norte QX7+ y Sur QX7+"
    result = perceive_with(catalog, report([ assert_span(turn, "manufacturer") ]), turn)

    assert_empty result.facts
    assert result.identities.none? { |item| item.slot == "manufacturer" }
  end

  test "a longer designator token stays written and does not become the shorter catalog designator" do
    catalog = equipment_catalog([
      equipment_row(brand: "Norte", designators: [ "VF5+" ])
    ])
    turn = "operador Norte VF5+X"
    result = perceive_with(catalog, report([ assert_span(turn, "manufacturer") ]), turn)

    manufacturer = result.facts.find { |item| item.slot == "manufacturer" }
    assert_equal "Norte", manufacturer.value
    assert_equal "user", manufacturer.source
    assert_equal [ "VF5+X" ], result.identifiers.map(&:value)
    assert result.facts.none? { |item| item.slot == "controller" }
    assert result.identities.none? { |item| item.value == "VF5+" || item.value == "Norte VF5+" }
  end

  test "the detailed Fermator span records the manufacturer and the model window" do
    KbDocument.create!(
      account: @owner, s3_key: "bulk_uploads/1/2026-08-31/VF5.pdf",
      display_name: "VF5", document_uid: "126cda62-64ad-4469-8674-a29f12e38d48", aliases: []
    )
    turn = "Estoy con un operador Fermator VF5+"
    result = Rag::TurnPerception.build(
      report([ assert_span("operador Fermator VF5+", "manufacturer") ]),
      turn: turn,
      episode: Rag::ActiveEpisode.new,
      catalog: Rag::DocumentIdentityCatalog.current,
      viewer_account: @owner
    )
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    settle(episode, result, turn)

    assert_equal "Fermator", episode.fact("manufacturer")["value"]
    assert_equal "user", episode.fact("manufacturer")["source"]
    assert_equal [ "Fermator VF5+" ], episode.identifiers.pluck("value")
    assert Rag::EquipmentIdentity.from_episode(episode).known?
  end

  test "both visible manuals keep Elemont and do not read CEA15 as CEA15+" do
    result = perceive_with(door_catalog, door_turn_raw, DOOR_TURN)
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    decision = settle(episode, result, DOOR_TURN)
    explained = Rag::QueryComposer.explain(state: episode, turn: DOOR_TURN, perception: result, decision: decision)
    identity = Rag::EquipmentIdentity.from_episode(episode)
    values = episode.identifiers.pluck("value")

    assert_equal "Elemont", episode.fact("manufacturer")["value"]
    assert_equal "user", episode.fact("manufacturer")["source"]
    assert_includes values, "Elemont MH"
    assert_includes values, "CEA15"
    assert_not_includes values, "CEA15+"
    assert_nil episode.fact("controller")
    assert result.facts.none? { |item| item.value == "CEA15+" || item.manufacturer == "Controles S.A." }
    assert identity.known?
    assert_nil Rag::DocumentIdentityScope.applicability_mode(identity)
    assert_equal "ready", decision.decision
    assert_nil decision.clarification
    assert_not_includes explained[:query].to_s, DOOR_DISPLAY
    assert_not_includes explained[:query].to_s, "CEA15+"
    assert_not_includes explained[:query].to_s, "Manual CEA15+"
  end

  test "an explicit CEA15+ resolves the controller without replacing Elemont" do
    episode = fact_episode("manufacturer", "Elemont", source: "catalog")
    episode.append_identifier!("Elemont MH", correlation_id: "seed")
    turn = "La placa es CEA15+"
    result = perceive_with(door_catalog, report([ assert_span("CEA15+", "controller") ]), turn, episode: episode)
    settle(episode, result, turn)

    assert_equal "CEA15+", episode.fact("controller")["value"]
    assert_equal "user", episode.fact("controller")["source"]
    assert_equal "Elemont", episode.fact("manufacturer")["value"]
    assert_equal "catalog", episode.fact("manufacturer")["source"]
    assert_includes episode.identifiers.pluck("value"), "Elemont MH"
    assert_not Rag::EquipmentIdentity.from_episode(episode).known?
  end

  test "a declared brand is the technician's and a hedge or a question stays catalog" do
    catalog = equipment_catalog([
      equipment_row(brand: "Elemont", designators: [ "MH" ], display_name: DOOR_DISPLAY)
    ])
    declared = "Elemont MH con placa CEA15; la puerta 1 no termina de cerrar."
    declared_raw = report([ assert_span("Elemont MH", nil) ])
    declared_result = perceive_with(catalog, declared_raw, declared)
    declared_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    settle(declared_episode, declared_result, declared)
    declared_identity = Rag::EquipmentIdentity.from_episode(declared_episode)

    assert_equal "user", declared_episode.fact("manufacturer")["source"]
    assert declared_identity.known?
    assert_nil Rag::DocumentIdentityScope.applicability_mode(declared_identity)
    assert declared_result.field_rejections.none? { |row| row["reason"] == "slot_hint" }

    hedge = "Creo que es un Elemont MH; la puerta no termina de cerrar."
    hedge_result = perceive_with(catalog, report([ assert_span("Elemont MH", "manufacturer") ]), hedge)
    hedge_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    settle(hedge_episode, hedge_result, hedge)
    hedge_identity = Rag::EquipmentIdentity.from_episode(hedge_episode)

    assert_equal "catalog", hedge_episode.fact("manufacturer")["source"]
    assert_not hedge_identity.known?
    assert_equal(
      Rag::DocumentIdentityScope::IDENTITY_UNKNOWN_REFERENCE,
      Rag::DocumentIdentityScope.applicability_mode(hedge_identity)
    )

    question = "¿Será un Elemont MH?"
    question_result = perceive_with(catalog, report([ assert_span("Elemont MH", "manufacturer") ]), question)
    question_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    settle(question_episode, question_result, question)

    assert_equal "catalog", question_episode.fact("manufacturer")["source"]
    assert_not Rag::EquipmentIdentity.from_episode(question_episode).known?
  end

  test "a declared controller does not turn the catalog manufacturer into a known identity" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    result = perceive(report([ assert_span("NICE3000", "controller") ]), "Es NICE3000")
    settle(episode, result, "Es NICE3000")

    assert_equal "user", episode.fact("controller")["source"]
    assert_equal "MONARCH", episode.fact("manufacturer")["value"]
    assert_equal "catalog", episode.fact("manufacturer")["source"]
    identity = Rag::EquipmentIdentity.from_episode(episode)
    assert_nil identity
    assert_equal(
      Rag::DocumentIdentityScope::IDENTITY_UNKNOWN_REFERENCE,
      Rag::DocumentIdentityScope.applicability_mode(identity)
    )
  end

  test "other correction wordings keep the replacement and drop only the retracted floor" do
    [
      "En realidad la cabina está cerca de planta 2, no de planta 1.",
      "Me equivoqué: la cabina está cerca de planta 2, no en planta 1.",
      "Corrijo: la cabina está cerca de planta 2 y no en planta 1."
    ].each do |turn|
      episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
      episode.append_observation!("detenida cerca de planta 1", correlation_id: "seed")
      episode.append_observation!("no hay personas dentro", correlation_id: "seed")
      result = perceive(observation_report([]), turn, episode: episode)
      settle(episode, result, turn)
      texts = episode.observations.pluck("text")

      assert texts.any? { |text| text.include?("planta 2") }, turn
      assert_includes texts, "no hay personas dentro", turn
      assert texts.none? { |text| text.match?(/(?<![[:alnum:]])planta 1(?![[:alnum:]])/) }, turn
    end
  end

  test "a corrected indicator replaces the previous one" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.append_observation!("El LED 7 está apagado", correlation_id: "seed")
    turn = "Corrijo: el LED que está apagado es el 5, no el 7."
    result = perceive(
      { "move" => "unclear", "assertions" => [], "observations" => [], "pending_resolution" => nil, "clarification_target" => "correction_target" },
      turn,
      episode: episode
    )
    settle(episode, result, turn)
    texts = episode.observations.pluck("text")

    assert_equal "correct", result.move
    assert texts.any? { |text| text.include?("LED") && text.include?("5") }
    assert texts.none? { |text| text.include?("LED 7") }
  end

  test "a retraction without a replacement leaves the stored observation" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.append_observation!("detenida cerca de planta 1", correlation_id: "seed")
    turn = "Corrijo: no de planta 1."
    result = perceive(observation_report([]), turn, episode: episode)
    settle(episode, result, turn)

    assert_includes episode.observations.pluck("text"), "detenida cerca de planta 1"
  end

  def label_episode(chosen)
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.assign_goal!(
      "En el plano seleccionado veo referencias a seguridad de puerta y a chapa",
      correlation_id: "seed"
    )
    episode.write_fact!(
      "manufacturer", status: "known", value: "Elemont", source: "user",
      correlation_id: "seed", at: Time.current.iso8601
    )
    episode.append_identifier!("Elemont MH", correlation_id: "seed", source: "user")
    episode.append_identifier!(chosen, correlation_id: "seed", source: "user")
    episode
  end

  def excerpt_episode(identifier, text)
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.assign_goal!("La puerta no responde", correlation_id: "seed")
    episode.append_identifier!(identifier, correlation_id: "seed", source: "user")
    episode.append_excerpts!([ { "text" => text, "cid" => "seed", "a" => 0, "b" => text.length, "source" => "turn_excerpt" } ])
    episode
  end

  test "a component named in an earlier turn and denied by name is replaced and retrieved" do
    cases = [
      [ "Elemont MH", "En el plano, ¿el trazo de Chapa nivel 2 se une a PasCom 24V donde lo cruza",
        "Me equivoqué: la referencia que estoy revisando es Chapa nivel 3, no Chapa nivel 2. ¿Cómo aparece ese recorrido?",
        "Chapa nivel 3", "Chapa nivel 2" ],
      [ "VF5+", "Todavía no he revisado el ajuste de #54 ni he hecho mediciones",
        "Me equivoqué: no es #54, es #52. ¿Qué hace ese ajuste?", "#52", "#54" ]
    ]
    cases.each do |identifier, earlier, turn, current, denied|
      episode = excerpt_episode(identifier, earlier)
      result = nil
      events = Rag::ValidationCapture.capture {
        result = perceive(correct_payload([ assert_span(current, "designator") ]), turn, episode: episode)
      }
      decision = settle(episode, result, turn)
      query = Rag::QueryComposer.call(state: episode, turn: turn, perception: result, decision: decision)
      applied = events.find { |row| row["kind"] == "perception_applied" }

      assert_equal "correct", result.move, turn
      assert_nil result.clarification_target
      assert decision.performs_retrieval?, turn
      assert_includes episode.identifiers.pluck("value"), current
      assert_includes query, current
      assert_not_includes query, denied
      assert applied["adjustments"].any? { |row| row["reason"] == "explicit_identifier_negation" }
    end
  end

  test "an earlier component the model negates itself is replaced like the recovered denial" do
    cases = [
      [ "Elemont MH", "En el plano, ¿el trazo de Chapa nivel 2 se une a PasCom 24V donde lo cruza",
        "Me equivoqué: la referencia que estoy revisando es Chapa nivel 3, no Chapa nivel 2. ¿Cómo aparece ese recorrido?",
        "Chapa nivel 3", "Chapa nivel 2" ],
      [ "VF5+", "Todavía no he revisado el ajuste de #54 ni he hecho mediciones",
        "Me equivoqué: no es #54, es #52. ¿Qué hace ese ajuste?", "#52", "#54" ],
      [ "Tablero TX-200", "En el esquema, ¿el contactor KM1 alimenta la bobina del freno",
        "Perdón, es el contactor KM2, no KM1. ¿Qué alimenta?", "KM2", "KM1" ]
    ]
    cases.each do |identifier, earlier, turn, current, denied|
      episode = excerpt_episode(identifier, earlier)
      sent = [ assert_span(current, "designator"), { "span" => denied, "act" => "negate", "slot_hint" => "designator" } ]
      result = nil
      events = Rag::ValidationCapture.capture {
        result = perceive(correct_payload(sent), turn, episode: episode)
      }
      decision = settle(episode, result, turn)
      query = Rag::QueryComposer.call(state: episode, turn: turn, perception: result, decision: decision)
      applied = events.find { |row| row["kind"] == "perception_applied" }

      assert_equal "correct", result.move, turn
      assert_nil result.clarification_target
      assert_equal "identifier", result.identities.find { |item| item.act == "negate" }.slot
      assert decision.performs_retrieval?, turn
      assert_includes episode.identifiers.pluck("value"), current
      assert_includes query, current
      assert_not_includes query, denied
      assert applied["adjustments"].none? { |row| row["reason"] == "correct_without_slot_negation" }
    end
  end

  test "a negate the model sends for a label the episode never had still asks" do
    episode = excerpt_episode("Elemont MH", "En el plano, ¿el trazo de Chapa nivel 2 se une a PasCom 24V donde lo cruza")
    turn = "Me equivoqué: es Chapa nivel 3, no Chapa nivel 5."
    sent = [ assert_span("Chapa nivel 3", "designator"), { "span" => "Chapa nivel 5", "act" => "negate", "slot_hint" => "designator" } ]
    result = perceive(correct_payload(sent), turn, episode: episode)

    assert_equal "unclear", result.move
    assert_equal "correction_target", result.clarification_target
  end

  test "a correction that does not name a replaced component from the episode still asks" do
    earlier = "En el plano, ¿el trazo de Chapa nivel 2 se une a PasCom 24V donde lo cruza"
    [
      [ "Me equivoqué con la referencia de antes.", [] ],
      [ "Me equivoqué: es Chapa nivel 3, no Chapa nivel 5.", [ assert_span("Chapa nivel 3", "designator") ] ]
    ].each do |turn, assertions|
      episode = excerpt_episode("Elemont MH", earlier)
      result = perceive(correct_payload(assertions), turn, episode: episode)
      decision = settle(episode, result, turn)

      assert_equal "unclear", result.move, turn
      assert_equal "correction_target", result.clarification_target
      assert_not decision.performs_retrieval?
    end
  end

  def correct_payload(assertions)
    { "move" => "correct", "assertions" => assertions, "observations" => [], "pending_resolution" => nil, "clarification_target" => nil }
  end

  test "a technical summary is a follow-up and an administrative turn stays meta" do
    summary = "Resúmeme lo que llevamos y dime qué observación segura sigue."
    paraphrase = "Resume el problema y dime la siguiente observación."
    [ summary, paraphrase ].each do |turn|
      result = nil
      events = Rag::ValidationCapture.capture { result = perceive(meta_payload, turn) }
      applied = events.find { |row| row["kind"] == "perception_applied" }
      assert_equal "follow_up", result.move, turn
      assert applied["adjustments"].any? { |row| row["reason"] == "technical_recap" }
    end

    assert_equal "meta", perceive(meta_payload, "hola").move
    assert_equal "meta", perceive(meta_payload, "¿Qué necesitas de mí?").move
    assert_equal "meta", perceive(meta_payload, "Te mando una foto.").move
  end

  test "a technical summary keeps the episode and reaches the generator with both intents" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.assign_goal!("la puerta no termina de cerrar", correlation_id: "seed")
    episode.write_fact!(
      "fault_code", status: "known", value: "18", source: "user",
      correlation_id: "seed", at: Time.current.iso8601
    )
    episode.append_rejected!("fault_code", "8")
    episode.append_observation!("El LED 7 está apagado", correlation_id: "seed")
    episode.append_observation!("no veo una obstrucción", correlation_id: "seed")
    episode_id = episode.episode_id
    turn = "Resume el problema y dime la siguiente observación."

    result = perceive(meta_payload, turn, episode: episode)
    decision = settle(episode, result, turn)

    assert_equal episode_id, episode.episode_id
    assert_equal "ready", decision.decision
    assert_nil decision.clarification
    assert_equal "18", episode.fact("fault_code")["value"]
    assert_includes episode.observations.pluck("text"), "El LED 7 está apagado"

    freeze_time do
      isolate_env("FIELD_COMPANION_EPISODE_ENABLED", "true") do
        isolate_env("FIELD_COMPANION_TURN_ENABLED", "true") do
          session = ConversationSession.create!(
            identifier: "web:summary:#{SecureRandom.hex(4)}",
            channel: "web",
            expires_at: 30.days.from_now,
            active_episode: episode.to_h
          )
          block = SessionContextBuilder.field_problem_block(session)
          prompt = Rag::CompanionGuidanceContext.build(
            question: turn,
            identity: nil,
            session_context: block,
            labels: [],
            locale: :es,
            mode: :unknown
          ).to_s

          assert_includes block, "la puerta no termina de cerrar"
          assert_includes block, "El LED 7 está apagado"
          assert_includes block, "Fault code: 18"
          assert_includes block, "Not current: fault code 8"
          assert_includes prompt, "Resume el problema"
          assert_includes prompt, "siguiente observación"
          assert_not_includes prompt, "Puedes seguir con lo que ya me contaste"
        end
      end
    end
  end

  def meta_payload
    {
      "move" => "meta",
      "assertions" => [],
      "observations" => [],
      "pending_resolution" => nil,
      "clarification_target" => nil
    }
  end

  def fact_episode(slot, value, source: "user")
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.write_fact!(
      slot, status: "known", value: value, source: source,
      correlation_id: "seed", at: Time.current.iso8601
    )
    episode
  end

  test "new work without an open job is a report and a real change stays new work" do
    opening = perceive(
      { "move" => "new_work", "assertions" => [], "observations" => [ "la puerta no cierra" ], "pending_resolution" => nil, "clarification_target" => nil },
      "la puerta no cierra"
    )
    assert_equal "report", opening.move

    episode = Rag::ActiveEpisode.open(correlation_id: "open-job", now: Time.current)
    episode.write_fact!(
      "manufacturer", status: "known", value: "Fermator", source: "user",
      correlation_id: "open-job", at: Time.current.iso8601
    )
    kept = perceive(
      { "move" => "follow_up", "assertions" => [], "observations" => [], "pending_resolution" => nil, "clarification_target" => nil },
      "¿Qué reviso?",
      episode: episode
    )
    changed = perceive(
      { "move" => "new_work", "assertions" => [], "observations" => [ "el variador no arranca" ], "pending_resolution" => nil, "clarification_target" => nil },
      "el variador no arranca",
      episode: episode
    )

    assert_equal "follow_up", kept.move
    assert_equal "new_work", changed.move
  end

  test "FIELD_CHECK_OUTCOME=false: a display code answers the stored code question by wording and another component does not" do
    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.pending_question = {
      "type" => "documented_context",
      "question" => "Pregunta: ¿qué código o estado muestra la MCINV4?",
      "targets" => [ { "item" => "Manual de maniobra.", "document_key" => "doc", "filename" => "p24.txt", "page" => "24" } ]
    }
    Rag::AnswerContract.stamp!(episode)
    turn = "El display marca EA."
    result = perceive(
      {
        "move" => "answer_pending",
        "assertions" => [ { "span" => "EA", "act" => "assert", "slot_hint" => "fault_code" } ],
        "observations" => [ turn ],
        "pending_resolution" => "value",
        "clarification_target" => nil
      },
      turn,
      episode: episode
    )
    settle(episode, result, turn)

    assert_not_equal "answer_pending", result.move
    assert episode.pending_question

    screen = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    screen.pending_question = code_question
    Rag::AnswerContract.stamp!(screen)
    paraphrase = "En pantalla marca EA."
    accepted = perceive(code_payload(paraphrase), paraphrase, episode: screen)
    settle(screen, accepted, paraphrase)

    assert_not_equal "answer_pending", accepted.move
    assert screen.pending_question

    other = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    other.pending_question = code_question
    Rag::AnswerContract.stamp!(other)
    brake = "El freno marca EA."
    blocked = perceive(
      {
        "move" => "answer_pending",
        "assertions" => [ { "span" => "EA", "act" => "assert", "slot_hint" => "fault_code" } ],
        "observations" => [ brake ],
        "pending_resolution" => "value",
        "clarification_target" => nil
      },
      brake,
      episode: other
    )
    settle(other, blocked, brake)

    assert_equal "report", blocked.move
    assert_equal "Pregunta: ¿qué código o estado muestra la MCINV4?", other.pending_question["question"]
  end

  # Stage 2: on a contract episode only a part_reply settles a part. The
  # interpreter that follows the prompt sends it; wording alone is not an answer.
  test "a display code settles the stored code question through its part reply, and without one the part stays open" do
    reply = ->(quote) { [ { "question_id" => "q1", "part_id" => "p1", "state" => "complete", "quote" => quote } ] }
    [ [ "El display marca EA.", "EA" ], [ "En pantalla marca EA.", "EA" ] ].each do |turn, quote|
      episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
      episode.pending_question = code_question
      Rag::AnswerContract.stamp!(episode)
      result = perceive(code_payload(turn).merge("part_replies" => reply.call(quote)), turn, episode: episode)
      settle(episode, result, turn)

      assert_equal "answer_pending", result.move
      assert_equal "complete", Rag::AnswerContract.part_state(episode, "p1")
      assert_empty Rag::AnswerContract.open_parts(episode)
    end

    silent = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    silent.pending_question = code_question
    Rag::AnswerContract.stamp!(silent)
    result = perceive(code_payload("El display marca EA."), "El display marca EA.", episode: silent)
    settle(silent, result, "El display marca EA.")

    assert_not_equal "answer_pending", result.move
    assert_nil Rag::AnswerContract.part_state(silent, "p1")
    assert_equal [ "p1" ], Rag::AnswerContract.open_parts(silent).pluck("id")
  end

  # Live 20261121T030711Z. The cab door not finishing its close names the
  # component and states none of the offered states, so it is not a partial.
  test "a different fact about the same component does not answer a choice of states" do
    question = "¿En este momento la puerta de cabina o de piso está abierta, o algún trinco queda sin cerrar?"
    pending = {
      "type" => "documented_context", "question" => question, "id" => "q1",
      "parts" => [ { "id" => "p1", "role" => "main", "text" => question } ],
      "targets" => []
    }
    payload = ->(quote) {
      {
        "move" => "answer_pending", "assertions" => [], "observations" => [ quote ],
        "pending_resolution" => nil, "clarification_target" => nil,
        "part_replies" => [ { "question_id" => "q1", "part_id" => "p1", "state" => "partial", "quote" => quote } ]
      }
    }
    unmatched = "La puerta de cabina no termina de cerrar"
    matched = "La puerta de cabina está abierta"

    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.pending_question = pending
    Rag::AnswerContract.stamp!(episode)
    result = perceive(payload.call(unmatched), unmatched, episode: episode)

    assert_empty result.part_replies
    assert_includes result.observations, unmatched
    assert_equal "report", result.move

    again = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    again.pending_question = pending
    Rag::AnswerContract.stamp!(again)
    closed = payload.call(unmatched)
    closed["part_replies"].first["state"] = "complete"
    released = perceive(closed, unmatched, episode: again)

    assert_empty released.part_replies

    live = "¿La puerta del ascensor está abierta o no cierra por completo en este momento?"
    live_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    live_episode.pending_question = pending.merge("question" => live, "parts" => [ { "id" => "p1", "role" => "main", "text" => live } ])
    Rag::AnswerContract.stamp!(live_episode)
    prefix = perceive(payload.call("no termina de cerrar"), "no termina de cerrar", episode: live_episode)

    assert_empty prefix.part_replies
    assert_not Rag::TurnPerception.choice_left_unanswered?(live, "No")

    # Live 20261121T193913Z. "abierta ahora" hid the state behind the last word.
    timed_now = "¿alguna puerta de cabina o de piso está abierta ahora?"
    now_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    now_episode.pending_question = pending.merge("question" => timed_now, "parts" => [ { "id" => "p1", "role" => "main", "text" => timed_now } ])
    Rag::AnswerContract.stamp!(now_episode)
    floor = perceive(payload.call(unmatched), unmatched, episode: now_episode)

    assert_equal [ "abierta" ], Rag::TurnPerception.offered_states(timed_now)
    assert_empty floor.part_replies

    timed = "¿la puerta de cabina o de piso está abierta cuando aparece EA?"
    timed_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    timed_episode.pending_question = pending.merge("question" => timed, "parts" => [ { "id" => "p1", "role" => "main", "text" => timed } ])
    Rag::AnswerContract.stamp!(timed_episode)
    late = perceive(payload.call(unmatched), unmatched, episode: timed_episode)
    shut = "La puerta de piso está cerrada"
    shut_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    shut_episode.pending_question = pending.merge("question" => timed, "parts" => [ { "id" => "p1", "role" => "main", "text" => timed } ])
    Rag::AnswerContract.stamp!(shut_episode)
    closed_door = perceive(payload.call(shut), shut, episode: shut_episode)

    assert_empty late.part_replies
    assert_equal [ "p1" ], closed_door.part_replies.pluck("part_id")

    single = "¿La puerta del ascensor está abierta en este momento?"
    single_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    single_episode.pending_question = pending.merge("question" => single, "parts" => [ { "id" => "p1", "role" => "main", "text" => single } ])
    Rag::AnswerContract.stamp!(single_episode)
    one_sided = perceive(payload.call(unmatched), unmatched, episode: single_episode)

    # A question with no alternatives offers no state to miss: the
    # interpreter judges that reply, not the wording.
    assert_equal [ "p1" ], one_sided.part_replies.pluck("part_id")

    kept = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    kept.pending_question = pending
    Rag::AnswerContract.stamp!(kept)
    answered = perceive(payload.call(matched), matched, episode: kept)
    motion = "¿el operador se mueve y se detiene antes de cerrar, o no se mueve?"
    motion_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    motion_episode.pending_question = pending.merge("question" => motion, "parts" => [ { "id" => "p1", "role" => "main", "text" => motion } ])
    Rag::AnswerContract.stamp!(motion_episode)
    still = perceive(payload.call("No se mueve"), "No se mueve", episode: motion_episode)

    assert_equal [ "p1" ], answered.part_replies.pluck("part_id")
    assert_equal "complete", answered.part_replies.first["state"]
    assert_equal "complete", still.part_replies.first["state"]
    assert_nil still.part_replies.first["missing"]

    three = "¿la hoja llega hasta el cierre o se detiene antes, o ves algo en la guía que la traba?"
    three_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    three_episode.pending_question = pending.merge("question" => three, "parts" => [ { "id" => "p1", "role" => "main", "text" => three } ])
    Rag::AnswerContract.stamp!(three_episode)
    one_side = perceive(payload.call("Se detiene antes"), "Se detiene antes", episode: three_episode)

    assert_equal "partial", one_side.part_replies.first["state"]

    held_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    held_episode.pending_question = pending.merge("question" => three, "parts" => [ { "id" => "p1", "role" => "main", "text" => three } ])
    Rag::AnswerContract.stamp!(held_episode)
    closed = payload.call("Se detiene antes")
    closed["part_replies"].first["state"] = "complete"
    held = perceive(closed, "Se detiene antes", episode: held_episode)

    assert_equal "partial", held.part_replies.first["state"]

    residue = "Encontré residuos en la guía y los retire"
    sill = "¿ves algo trabado o rozando en la pisadera en ese punto?"
    sill_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    sill_episode.pending_question = pending.merge("question" => sill, "parts" => [ { "id" => "p1", "role" => "main", "text" => sill } ])
    Rag::AnswerContract.stamp!(sill_episode)
    found = perceive(payload.call(residue), residue, episode: sill_episode)

    assert_equal "partial", found.part_replies.first["state"]

    first = "Si fue solo la primera vez"
    later = "¿Después de esa primera apertura lenta, las maniobras siguientes vuelven a velocidad normal?"
    first_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    first_episode.pending_question = pending.merge("question" => later, "parts" => [ { "id" => "p1", "role" => "main", "text" => later } ])
    Rag::AnswerContract.stamp!(first_episode)
    confirmed = perceive(payload.call(first), first, episode: first_episode)

    assert_equal "complete", confirmed.part_replies.first["state"]

    speed = "¿la maniobra siguiente, sin nuevo corte, abre a velocidad normal?"
    speed_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    speed_episode.pending_question = pending.merge("question" => speed, "parts" => [ { "id" => "p1", "role" => "main", "text" => speed } ])
    Rag::AnswerContract.stamp!(speed_episode)
    only_first = perceive(payload.call(first), first, episode: speed_episode)

    assert_equal "complete", only_first.part_replies.first["state"]

    both = "¿la lentitud ocurre solo en la primera maniobra después del corte y la siguiente abre a velocidad normal?"
    both_episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    both_episode.pending_question = pending.merge("question" => both, "parts" => [ { "id" => "p1", "role" => "main", "text" => both } ])
    Rag::AnswerContract.stamp!(both_episode)
    half = perceive(payload.call(first), first, episode: both_episode)

    assert_equal "partial", half.part_replies.first["state"]

    episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
    episode.pending_question = pending
    result = perceive(payload.call(unmatched), unmatched, episode: episode)

    assert_empty result.part_replies
  end

  # Without a part reply the open part stays open, whatever the wording of a
  # short turn. The interpreter judges coverage; Ruby does not fill it in.
  test "a short report without a part reply leaves the open part open" do
    question = "¿ves algún obstáculo o traba en el recorrido de las hojas de la puerta de cabina, o las hojas se mueven pero no completan el cierre?"
    [ "No se mueve", "Está quieta", "No hay obstáculo" ].each do |turn|
      payload = {
        "move" => "answer_pending", "assertions" => [], "observations" => [ turn ],
        "pending_resolution" => "value", "clarification_target" => nil, "part_replies" => []
      }
      episode = Rag::ActiveEpisode.open(correlation_id: "seed", now: Time.current)
      episode.pending_question = {
        "type" => "documented_context", "question" => question, "id" => "q2", "targets" => [],
        "parts" => [ { "id" => "p2", "role" => "main", "text" => question } ]
      }
      Rag::AnswerContract.stamp!(episode)
      result = perceive(payload, turn, episode: episode)
      settle(episode, result, turn)

      assert_empty result.part_replies, turn
      assert_equal [ "p2" ], Rag::AnswerContract.open_parts(episode).pluck("id"), turn
      assert_nil episode.next_check_note, turn
    end
  end

  def code_question
    {
      "type" => "documented_context",
      "question" => "Pregunta: ¿qué código o estado muestra la MCINV4?",
      "targets" => [ { "item" => "Manual de maniobra.", "document_key" => "doc", "filename" => "p24.txt", "page" => "24" } ]
    }
  end

  def code_payload(turn)
    {
      "move" => "answer_pending",
      "assertions" => [ { "span" => "EA", "act" => "assert", "slot_hint" => "fault_code" } ],
      "observations" => [ turn ],
      "pending_resolution" => "value",
      "clarification_target" => nil
    }
  end

  def settle(episode, result, turn)
    decision = Rag::RoutePolicy.call(previous: episode, perception: result, focus_count: 0)
    Rag::WorkContextReducer.apply!(
      episode: episode, perception: result, decision: decision,
      turn: turn, correlation_id: "seed", now: Time.current
    )
    decision
  end

  def active_values(episode)
    episode.facts.values.filter_map { |fact| fact["value"] if fact.is_a?(Hash) && fact["status"] == "known" } +
      Array(episode.identifiers).pluck("value")
  end

  test "a stated brand stays the manufacturer when its designator does not match" do
    catalog = equipment_catalog([
      equipment_row(brand: "Nadir", designators: [ "ZX9" ], display_name: "Manual ZX9")
    ])
    turn = "nADIR con ZX9Q"
    result = perceive_with(catalog, report([ assert_span(turn) ]), turn)

    manufacturer = result.facts.find { |item| item.slot == "manufacturer" && item.act == "assert" }
    assert_equal "Nadir", manufacturer.value
    assert_equal "user", manufacturer.source
    assert_equal [ "ZX9Q" ], result.identifiers.map(&:value)
    assert result.facts.none? { |item| item.slot == "controller" }
    assert result.identities.none? { |item| item.value == "ZX9" }
  end

  test "a brand inside a longer span and its designator become the manufacturer" do
    turn = "Estoy con MONARCH caja y NICE3000"
    result = perceive(report([
      assert_span("MONARCH caja", "equipment_model"),
      assert_span("NICE3000", "model_or_controller")
    ]), turn)

    manufacturer = result.facts.find { |item| item.slot == "manufacturer" && item.act == "assert" }
    assert_equal "MONARCH", manufacturer.value
    assert_equal "user", manufacturer.source
    assert result.facts.any? { |item| item.slot == "controller" && item.value == "NICE3000" }
  end

  test "a designator without a type still names its brand when the turn says that brand" do
    catalog = equipment_catalog([
      equipment_row(brand: "Nadir", designators: [ "ZX9" ], display_name: "Manual ZX9")
    ])
    turn = "Equipo Nadir caja con ZX9"
    result = perceive_with(catalog, report([
      assert_span("Nadir caja"),
      assert_span("ZX9")
    ]), turn)

    manufacturer = result.facts.find { |item| item.slot == "manufacturer" && item.act == "assert" }
    assert_equal "Nadir", manufacturer.value
    assert_equal "user", manufacturer.source
  end

  test "a designator of another brand does not become this manufacturer" do
    catalog = equipment_catalog([
      equipment_row(brand: "Nadir", designators: [ "ZX9" ], display_name: "Manual ZX9")
    ])
    turn = "Equipo Otro caja con ZX9"
    result = perceive_with(catalog, report([
      assert_span("Otro caja"),
      assert_span("ZX9")
    ]), turn)

    assert result.facts.none? { |item| item.slot == "manufacturer" }
  end

  test "a designator confirmed for two brands does not name a manufacturer" do
    catalog = equipment_catalog([
      equipment_row(brand: "Nadir", designators: [ "ZX9" ], display_name: "Manual ZX9"),
      equipment_row(brand: "Pylon", designators: [ "ZX9" ], display_name: "Manual Pylon ZX9")
    ])
    turn = "Equipo Nadir caja con ZX9"
    result = perceive_with(catalog, report([
      assert_span("Nadir caja"),
      assert_span("ZX9")
    ]), turn)

    assert result.facts.none? { |item| item.slot == "manufacturer" }
  end

  def perceive(raw, turn, episode: Rag::ActiveEpisode.new, viewer: @owner)
    Rag::TurnPerception.build(
      raw, turn: turn, episode: episode, catalog: @catalog, viewer_account: viewer
    )
  end

  def observation_report(observations)
    { "move" => "report", "assertions" => [], "observations" => observations, "pending_resolution" => nil, "clarification_target" => nil }
  end

  def report(assertions)
    { "move" => "report", "assertions" => assertions, "observations" => [], "pending_resolution" => nil, "clarification_target" => nil }
  end

  def answer(resolution, assertions)
    { "move" => "answer_pending", "assertions" => assertions, "observations" => [], "pending_resolution" => resolution, "clarification_target" => nil }
  end

  def assert_span(span, hint = nil)
    { "span" => span, "act" => "assert", "slot_hint" => hint }
  end

  def negate_span(span)
    { "span" => span, "act" => "negate", "slot_hint" => nil }
  end

  def door_turn_raw
    {
      "move" => "report",
      "assertions" => [
        { "span" => "Elemont MH", "act" => "assert", "slot_hint" => "manufacturer" },
        { "span" => "CEA15", "act" => "assert", "slot_hint" => "controller" },
        { "span" => "la puerta 1 no termina de cerrar", "act" => "assert", "slot_hint" => nil },
        { "span" => "el imán no magnetiza", "act" => "assert", "slot_hint" => nil }
      ],
      "observations" => [ "la puerta 1 no termina de cerrar", "el imán no magnetiza" ],
      "pending_resolution" => nil,
      "clarification_target" => nil
    }
  end

  def perceive_with(catalog, raw, turn, episode: Rag::ActiveEpisode.new, viewer: @owner)
    Rag::TurnPerception.build(raw, turn: turn, episode: episode, catalog: catalog, viewer_account: viewer)
  end

  def equipment_catalog(rows)
    Rag::DocumentIdentityCatalog.new({ "documents" => rows })
  end

  def door_catalog
    equipment_catalog([
      equipment_row(brand: "Elemont", designators: [ "MH" ], display_name: DOOR_DISPLAY),
      equipment_row(
        brand: "Controles S.A.",
        designators: [ { "value" => "CEA15+", "type" => "controller" } ],
        display_name: "Manual CEA15+"
      )
    ])
  end

  def equipment_row(brand:, designators:, confirmed: true, display_name: brand)
    uid = SecureRandom.uuid
    key = "manuals/#{uid}.pdf"
    KbDocument.create!(
      account: @owner, s3_key: key, display_name: display_name, document_uid: uid, aliases: []
    )
    {
      "account_id" => @owner.id.to_s,
      "document_id" => uid,
      "s3_key" => key,
      "display_name" => display_name,
      "brands" => [ brand ],
      "designators" => designators,
      "generic" => false,
      "confirmed" => confirmed
    }
  end

  def field_problem(episode)
    session = ConversationSession.create!(
      identifier: "web:compound_#{SecureRandom.hex(3)}",
      channel: "web",
      expires_at: 30.days.from_now,
      active_episode: episode.to_h
    )
    keys = %w[FIELD_COMPANION_EPISODE_ENABLED FIELD_COMPANION_TURN_ENABLED]
    previous = keys.index_with { |key| ENV[key] }
    ENV["FIELD_COMPANION_EPISODE_ENABLED"] = "true"
    ENV["FIELD_COMPANION_TURN_ENABLED"] = "true"
    SessionContextBuilder.field_problem_block(session)
  ensure
    previous&.each { |key, old| old.nil? ? ENV.delete(key) : ENV[key] = old }
  end
end
