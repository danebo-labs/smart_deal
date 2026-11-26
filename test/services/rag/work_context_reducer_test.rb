# frozen_string_literal: true

require "test_helper"

class Rag::WorkContextReducerTest < ActiveSupport::TestCase
  setup do
    @now = Time.zone.parse("2026-10-06 15:00:00 UTC")
  end

  test "a degraded turn only keeps an asserted measurement from the admitted text" do
    episode = open_episode
    assert_empty episode.observations
    [
      "¿Medí 12 Vcc?",
      "No medí 12 Vcc.",
      "Si medí 12 Vcc, pudo fallar el cable.",
      "Medí el circuito y el manual indica 12 Vcc."
    ].each do |text|
      Rag::WorkContextReducer.retain_reported_measurement!(
        episode: episode, turn: text, correlation_id: "photo:excluded", now: @now)
    end
    assert_empty episode.observations

    Rag::WorkContextReducer.retain_reported_measurement!(
      episode: episode, turn: "Medimos en la entrada -2,5 mA. Adjuntamos la foto.",
      correlation_id: "photo:reported", now: @now)
    assert_equal [ { "text" => "Medimos en la entrada -2,5 mA", "correlation_id" => "photo:reported" } ], episode.observations
    assert_empty episode.replies
    assert_empty episode.identifiers
  end

  test "a fault-code correction stores 18 and keeps 8 rejected" do
    episode = open_episode
    episode.write_fact!(
      "fault_code", status: "known", value: "8", source: "user",
      correlation_id: "seed", at: @now.iso8601
    )
    episode.append_observation!("El display muestra código 8", correlation_id: "seed")
    episode.append_observation!("detenida cerca de planta 1", correlation_id: "seed")
    turn = "No, leí mal: era código 18, no 8."

    with_owner { settle(episode, correction_payload, turn) }

    fact = episode.fact("fault_code")
    assert_equal "known", fact["status"]
    assert_equal "18", fact["value"]
    assert_equal "user", fact["source"]
    assert_includes episode.rejected.pluck("value"), "8"
    assert_not_includes episode.rejected.pluck("value"), "18"
    assert episode.observations.any? { |row| row["text"].include?("planta 1") }
    assert episode.observations.none? { |row| row["text"].match?(/(?<![[:alnum:]])8(?![[:alnum:]])/) }
  end

  test "rejecting fault code 8 keeps an independent 8 and the goal" do
    episode = open_episode
    episode.assign_goal!("la puerta 8 no cierra", correlation_id: "seed")
    episode.write_fact!(
      "fault_code", status: "known", value: "8", source: "user",
      correlation_id: "seed", at: @now.iso8601
    )
    [
      "El display muestra código 8",
      "El LED 8 está apagado",
      "la puerta 8 no cierra",
      "detenida en planta 8"
    ].each { |text| episode.append_observation!(text, correlation_id: "seed") }
    turn = "No, leí mal: era código 18, no 8."

    with_owner { settle(episode, correction_payload, turn) }

    texts = episode.observations.pluck("text")
    assert_equal "18", episode.fact("fault_code")["value"]
    assert_equal "la puerta 8 no cierra", episode.goal["text"]
    assert_includes texts, "El LED 8 está apagado"
    assert_includes texts, "la puerta 8 no cierra"
    assert_includes texts, "detenida en planta 8"
    assert texts.none? { |text| text.match?(/\bc[oó]digo\s+8\b/i) }
  end

  test "a check keeps the act said before its subject and does not overwrite a different act" do
    episode = open_episode
    episode.assign_goal!("la puerta se reabre sola", correlation_id: "seed")
    with_owner do
      settle(episode, checks_payload("fotocélula", "done", "no está activada"), "Ya revisé la fotocélula y no está activada.")
      settle(episode, checks_payload("fotocélula", "done", nil), "Desconecté la fotocélula.")
      settle(episode, checks_payload("#54", "not_done", nil), "No he comprobado el #54.")
      settle(episode, checks_payload("el #54", "done", nil), "Ya comprobé el #54.")
    end

    photocell = episode.checks.select { |row| row["subject"] == "fotocélula" }
    assert_equal [ [ "check" ], [ "disconnect" ] ], photocell.pluck("operation")
    assert_equal "no está activada", photocell.first["result"]
    assert_equal [ "done" ], episode.checks.select { |row| row["subject"].include?("54") }.pluck("status")
  end

  test "a continuity echo does not replace the open checks" do
    episode = open_episode
    episode.assign_goal!("la puerta no termina de cerrar", correlation_id: "seed")
    episode.append_observation!("El LED 7 está apagado", correlation_id: "seed")
    turn = "Sigue igual."

    with_owner { settle(episode, report_payload([ "Sigue igual" ]), turn) }

    assert_equal "la puerta no termina de cerrar", episode.goal["text"]
    assert_equal [ "El LED 7 está apagado" ], episode.observations.pluck("text")
  end

  test "a symptom sentence does not take an identifier slot from the equipment" do
    episode = open_episode
    turn = "Elemont MH con placa CEA15; la puerta 1 no termina de cerrar y el imán no magnetiza."
    with_owner do
      settle(
        episode,
        report_payload(
          [ "la puerta 1 no termina de cerrar", "el imán no magnetiza" ],
          [
            { "span" => "Elemont MH", "act" => "assert" },
            { "span" => "CEA15", "act" => "assert" },
            { "span" => "la puerta 1 no termina de cerrar", "act" => "assert" },
            { "span" => "el imán no magnetiza", "act" => "assert" }
          ]
        ),
        turn
      )
    end

    values = episode.identifiers.pluck("value")
    assert_includes values, "Elemont MH"
    assert_includes values, "CEA15"
    assert values.none? { |value| value.include?("puerta") || value.include?("imán") }
  end

  test "a no-code report stores fault_code absent_confirmed" do
    episode = open_episode
    turn = "Solo lo he visto en planta 3; en otras plantas no lo observé. No aparece código de falla."

    with_owner do
      settle(episode, report_payload([ "Solo lo he visto en planta 3", "No aparece código de falla" ]), turn)
    end

    fact = episode.fact("fault_code")
    assert_equal "absent_confirmed", fact["status"]
    assert_nil fact["value"]
    assert episode.observations.any? { |row| row["text"] == "No aparece código de falla" }
  end

  test "an unmatched negate does not become an absent fault code" do
    episode = open_episode
    episode.assign_goal!("queda pasado de nivel", correlation_id: "seed")
    turn = "No veo ningún código de falla"

    with_owner { settle(episode, report_payload([], [ { "span" => turn, "act" => "negate" } ]), turn) }

    assert_nil episode.fact("fault_code")
  end

  test "a correction of a different door does not delete the other floor" do
    episode = open_episode
    episode.append_observation!("la puerta de planta 1 está cerrada", correlation_id: "seed")
    turn = "Corrijo la puerta de planta 2: la puerta de planta 2 está abierta."

    with_owner { settle(episode, report_payload([ "la puerta de planta 2 está abierta" ]), turn) }

    texts = episode.observations.pluck("text")
    assert_includes texts, "la puerta de planta 1 está cerrada"
    assert_includes texts, "la puerta de planta 2 está abierta"
  end

  test "a retracted floor inside a longer observation keeps the independent fact" do
    episode = seeded_turn_episode
    turn = "Corrijo algo de antes: la cabina está detenida cerca de planta 2, no de planta 1. No lo sé."
    raw = {
      "move" => "correct",
      "assertions" => [ { "span" => "planta 2", "act" => "assert", "slot_hint" => nil } ],
      "observations" => [],
      "pending_resolution" => nil,
      "clarification_target" => nil
    }

    decision = nil
    with_owner { decision = settle(episode, raw, turn) }
    stored = travel_to(@now) { Rag::ActiveEpisode.parse(episode.to_h, now: @now) }
    texts = stored.observations.pluck("text")
    explained = Rag::QueryComposer.explain(
      state: stored, turn: turn, perception: perception_for(stored, raw, turn), decision: decision
    )

    assert_includes texts, "la cabina está detenida cerca de planta 2"
    assert_includes texts, "no hay personas dentro"
    assert texts.none? { |text| text.match?(/(?<![[:alnum:]])planta 1(?![[:alnum:]])/i) }
    assert_includes texts, "La puerta llega al marco, pero vuelve a abrir"
    assert_includes texts, "no veo una obstrucción"
    assert_includes texts, "El LED 7 está apagado"
    assert_includes texts, "Al pedir cierre se oye un clic, pero no termina de cerrar"
    assert_equal "18", stored.fact("fault_code")["value"]
    assert_includes stored.rejected.pluck("value"), "8"
    assert stored.goal["text"].match?(/(?<![[:alnum:]])planta 2(?![[:alnum:]])/i)
    assert_not stored.goal["text"].match?(/(?<![[:alnum:]])planta 1(?![[:alnum:]])/i)
    assert_includes explained[:query], "planta 2"
    assert_includes explained[:query], "no hay personas dentro"
    assert_not_includes explained[:query], "planta 1 y no hay personas dentro"

    travel_to @now do
      with_owner do
        session = ConversationSession.create!(
          identifier: "web:plant:#{SecureRandom.hex(4)}",
          channel: "web",
          expires_at: 30.days.from_now,
          active_episode: stored.to_h
        )
        block = SessionContextBuilder.field_problem_block(session)
        obs = block.lines.grep(/\AObs:/).join
        assert_match(/Goal:.*planta 2/i, block)
        assert_includes obs, "no hay personas dentro"
        assert_not block.match?(/(?<![[:alnum:]])planta 1(?![[:alnum:]])/i)
        assert_includes block, "Fault code: 18"
        assert_includes block, "El LED 7 está apagado"
      end
    end
  end

  test "a retracted floor drops that observation and keeps the replacement" do
    episode = open_episode
    episode.append_observation!("detenida cerca de planta 1", correlation_id: "seed")
    episode.append_observation!("no hay personas dentro", correlation_id: "seed")
    turn = "Corrijo algo de antes: la cabina está detenida cerca de planta 2, no de planta 1."

    with_owner { settle(episode, report_payload([ "detenida cerca de planta 2" ]), turn) }

    texts = episode.observations.pluck("text")
    assert texts.any? { |text| text.include?("planta 2") }
    assert_includes texts, "no hay personas dentro"
    assert texts.none? { |text| text.match?(/(?<![[:alnum:]])planta 1(?![[:alnum:]])/i) }
  end

  test "correcting a code does not leave a residual phrase as the goal" do
    episode = open_episode
    episode.assign_goal!("El display muestra código 8", correlation_id: "seed")
    [
      "El display muestra código 8",
      "La cabina está detenida cerca de planta 1 y no hay personas dentro",
      "La puerta llega al marco, pero vuelve a abrir",
      "El LED 7 está apagado"
    ].each { |text| episode.append_observation!(text, correlation_id: "seed") }
    turn = "No, leí mal: era código 18, no 8."

    with_owner { settle(episode, correction_payload, turn) }

    assert_equal "18", episode.fact("fault_code")["value"]
    assert_not_equal "El display muestra", episode.goal["text"]
    assert episode.goal["text"].match?(/puerta|planta/i)
    assert_includes episode.observations.pluck("text"), "El LED 7 está apagado"
    assert_includes episode.observations.pluck("text"), "La puerta llega al marco, pero vuelve a abrir"

    kept = episode.goal["text"]
    with_owner { settle(episode, { "move" => "follow_up", "assertions" => [], "observations" => [], "pending_resolution" => nil, "clarification_target" => nil }, "¿Y ahora?") }
    with_owner { settle(episode, report_payload([ "Sigue igual" ]), "Sigue igual.") }

    assert_equal kept, episode.goal["text"]
  end

  test "a click inside an observation is not equipment identity" do
    episode = open_episode
    episode.assign_goal!("la puerta no termina de cerrar", correlation_id: "seed")
    turn = "Al pedir cierre se oye un clic, pero no termina de cerrar."
    raw = report_payload(
      [ turn.delete_suffix(".") ],
      [
        { "span" => "clic", "act" => "assert" },
        { "span" => "no termina de cerrar", "act" => "assert" }
      ]
    )

    with_owner { settle(episode, raw, turn) }

    assert_includes episode.observations.pluck("text"), "Al pedir cierre se oye un clic, pero no termina de cerrar"
    assert_empty episode.identifiers
    assert_equal "la puerta no termina de cerrar", episode.goal["text"]
  end

  test "a floor and an indicator state stay observations when asserted without a slot" do
    episode = open_episode
    turn = "planta 2. LED 7 apagado."
    raw = report_payload(
      [ "planta 2", "LED 7 apagado" ],
      [
        { "span" => "planta 2", "act" => "assert" },
        { "span" => "LED 7 apagado", "act" => "assert" }
      ]
    )

    with_owner { settle(episode, raw, turn) }

    texts = episode.observations.pluck("text")
    assert_includes texts, "planta 2"
    assert_includes texts, "LED 7 apagado"
    assert_empty episode.identifiers
    assert_nil episode.fact("manufacturer")
    assert_nil episode.fact("model")
    assert_nil episode.fact("controller")
    assert_not Rag::EquipmentIdentity.from_episode(episode)&.known?
  end

  test "a designator inside an observation stays identity and a reread keeps it out of the symptom slots" do
    episode = open_episode
    turn = "El Elemont MH con placa CEA15 y controlador NICE3000 no cierra y se oye un clic. planta 2. LED 7 apagado."
    raw = report_payload(
      [
        "El Elemont MH con placa CEA15 y controlador NICE3000 no cierra y se oye un clic",
        "planta 2",
        "LED 7 apagado"
      ],
      [
        { "span" => "Elemont MH", "act" => "assert" },
        { "span" => "CEA15", "act" => "assert" },
        { "span" => "NICE3000", "act" => "assert" },
        { "span" => "clic", "act" => "assert" },
        { "span" => "planta 2", "act" => "assert" },
        { "span" => "LED 7 apagado", "act" => "assert" }
      ]
    )

    with_owner { settle(episode, raw, turn) }

    assert_equal [ "Elemont MH", "CEA15", "NICE3000" ], episode.identifiers.pluck("value")
    texts = episode.observations.pluck("text")
    assert_includes texts, "El Elemont MH con placa CEA15 y controlador NICE3000 no cierra y se oye un clic"
    assert_includes texts, "planta 2"
    assert_includes texts, "LED 7 apagado"
    assert_nil episode.fact("manufacturer")
    assert_nil episode.fact("model")
    assert_nil episode.fact("controller")
    identity = Rag::EquipmentIdentity.from_episode(episode)
    assert identity
    assert_not identity.known?
    assert_not_includes episode.to_json, "CEA15+"

    travel_to @now do
      stored = Rag::ActiveEpisode.parse(episode.to_h, now: @now)
      assert_equal [ "Elemont MH", "CEA15", "NICE3000" ], stored.identifiers.pluck("value")
      assert_includes stored.observations.pluck("text"), "planta 2"
      assert_includes stored.observations.pluck("text"), "LED 7 apagado"
      with_owner do
        session = ConversationSession.create!(
          identifier: "web:identity:#{SecureRandom.hex(4)}",
          channel: "web",
          expires_at: 30.days.from_now,
          active_episode: stored.to_h
        )
        reread = Rag::ActiveEpisode.parse(session.reload.active_episode, now: @now)
        assert_equal [ "Elemont MH", "CEA15", "NICE3000" ], reread.identifiers.pluck("value")
        assert_includes reread.observations.pluck("text"), "planta 2"
        assert_includes reread.observations.pluck("text"), "LED 7 apagado"
        assert reread.observations.any? { |item| item["text"].include?("clic") }
      end
    end
  end

  test "a valid opening keeps identity and the problem when a code is corrected" do
    episode = open_episode
    opening = "Elemont MH con placa CEA15; la puerta 1 no termina de cerrar y el imán no magnetiza."
    with_owner do
      settle(
        episode,
        report_payload(
          [ "la puerta 1 no termina de cerrar", "el imán no magnetiza" ],
          [
            { "span" => "Elemont MH", "act" => "assert" },
            { "span" => "CEA15", "act" => "assert" }
          ]
        ),
        opening
      )
    end
    goal = episode.goal["text"]
    with_owner { settle(episode, correction_payload, "No, leí mal: era código 18, no 8.") }

    assert_equal goal, episode.goal["text"]
    assert_includes episode.identifiers.pluck("value"), "Elemont MH"
    assert_includes episode.identifiers.pluck("value"), "CEA15"
    assert_equal "18", episode.fact("fault_code")["value"]
    assert_nil episode.fact("manufacturer")
    assert_not_equal "El display muestra", episode.goal["text"]
  end

  test "new work on a fresh episode replaces the goal" do
    episode = open_episode
    turn = "otra falla: la puerta no abre"
    with_owner { settle(episode, report_payload([ "la puerta no abre" ]).merge("move" => "new_work"), turn) }

    assert_includes episode.goal["text"], "la puerta no abre"
  end

  test "a bare state inside the reported observation replaces the stored value and keeps the others" do
    [
      {
        stored: [ "la puerta vuelve a abrirse", "El LED de fotocélula está apagado", "No veo obstrucción" ],
        turn: "Corrijo solo el estado del LED: el LED de fotocélula está encendido, no apagado.",
        reported: "el LED de fotocélula está encendido, no apagado",
        kept: "el LED de fotocélula está encendido",
        dropped: /apagado/i
      },
      {
        stored: [ "el sensor de puerta está apagado", "el indicador de piso está apagado" ],
        turn: "Corrijo: el sensor de puerta está encendido, no apagado.",
        reported: "el sensor de puerta está encendido, no apagado",
        kept: "el sensor de puerta está encendido",
        dropped: /el sensor de puerta está apagado/i
      }
    ].each do |row|
      episode = open_episode
      row[:stored].each { |text| episode.append_observation!(text, correlation_id: "seed") }

      with_owner { settle(episode, correct_observation(row[:reported]), row[:turn]) }

      texts = episode.observations.pluck("text")
      assert_includes texts, row[:kept], row[:turn]
      row[:stored].each do |text|
        next if text.match?(row[:dropped])

        assert_includes texts, text, row[:turn]
      end
      assert texts.none? { |text| text.match?(row[:dropped]) }, row[:turn]
    end
  end

  test "supported correction formats keep the replacement and the other observations" do
    sibling = "no hay personas dentro"
    formats = [
      {
        stored: "detenida cerca de planta 1",
        turn: "En realidad la cabina está cerca de planta 2, no de planta 1.",
        kept: /planta 2/,
        dropped: /(?<![[:alnum:]])planta 1(?![[:alnum:]])/
      },
      {
        stored: "detenida cerca de planta 1",
        turn: "Me equivoqué: la cabina está cerca de planta 2, no en planta 1.",
        kept: /planta 2/,
        dropped: /(?<![[:alnum:]])planta 1(?![[:alnum:]])/
      },
      {
        stored: "detenida cerca de planta 1",
        turn: "Corrijo: la cabina está cerca de planta 2 y no en planta 1.",
        kept: /planta 2/,
        dropped: /(?<![[:alnum:]])planta 1(?![[:alnum:]])/
      },
      {
        stored: "detenida cerca de planta 1",
        turn: "La cabina queda cerca de planta 2, no de planta 1.",
        kept: /planta 2/,
        dropped: /(?<![[:alnum:]])planta 1(?![[:alnum:]])/
      },
      {
        stored: "El LED 7 está apagado",
        turn: "Corrijo: el LED que está apagado es el 5, no el 7.",
        kept: /LED.*5/,
        dropped: /LED 7/
      },
      {
        stored: "El LED de fotocélula está encendido",
        turn: "Corrijo: el LED está apagado, no encendido.",
        kept: /LED de fotocélula está apagado/,
        dropped: /encendido/
      },
      {
        stored: "el sensor de puerta está apagado",
        turn: "Corrijo: el sensor de puerta está encendido, no apagado.",
        reported: "el sensor de puerta está encendido",
        kept: /el sensor de puerta está encendido/,
        dropped: /el sensor de puerta está apagado/
      }
    ]

    formats.each do |row|
      episode = open_episode
      episode.append_observation!(row[:stored], correlation_id: "seed")
      episode.append_observation!(sibling, correlation_id: "seed")

      with_owner { settle(episode, correct_observation(row[:reported]), row[:turn]) }

      texts = episode.observations.pluck("text")
      assert texts.any? { |text| text.match?(row[:kept]) }, row[:turn]
      assert_includes texts, sibling, row[:turn]
      assert texts.none? { |text| text.match?(row[:dropped]) }, row[:turn]
    end
  end

  test "a correct move stores encendido when the observation still names the denied state" do
    episode = open_episode
    episode.append_observation!("El LED está apagado", correlation_id: "seed")
    episode.append_observation!("no veo obstrucción", correlation_id: "seed")
    turn = "orrijo un dato: el LED está encendido, no apagado."

    with_owner { settle(episode, correct_observation("el LED está encendido, no apagado"), turn) }

    texts = episode.observations.pluck("text")
    assert_includes texts, "el LED está encendido"
    assert_includes texts, "no veo obstrucción"
    assert texts.none? { |text| text.match?(/apagado/i) }
  end

  test "a generic led contrast leaves two different leds in place" do
    episode = open_episode
    stored = [ "El LED de fotocélula está apagado", "El LED de estado está apagado" ]
    stored.each { |text| episode.append_observation!(text, correlation_id: "seed") }
    turn = "orrijo un dato: el LED está encendido, no apagado."

    with_owner { settle(episode, correct_observation("el LED está encendido, no apagado"), turn) }

    texts = episode.observations.pluck("text")
    stored.each { |text| assert_includes texts, text, turn }
  end

  test "an uncertain led report does not retract the stored state" do
    episode = open_episode
    episode.append_observation!("El LED está apagado", correlation_id: "seed")
    turn = "orrijo un dato: el LED está encendido, no sé."

    with_owner { settle(episode, correct_observation("el LED está encendido, no sé"), turn) }

    assert_includes episode.observations.pluck("text"), "El LED está apagado"
  end

  test "a repeated led state correction keeps the new state as the current observation" do
    episode = open_episode
    episode.append_observation!("El LED está apagado", correlation_id: "seed")
    episode.append_observation!("El LED está apagado y no veo obstrucción", correlation_id: "seed")
    episode.append_observation!("El LED de fotocélula está apagado", correlation_id: "seed")
    turn = "Corrijo un dato: el LED está encendido, no apagado."

    with_owner { settle(episode, correct_observation("el LED está encendido"), turn) }

    texts = episode.observations.pluck("text")
    assert_includes texts, "el LED está encendido"
    assert_includes texts, "no veo obstrucción"
    assert texts.none? { |text| text.match?(/apagado/i) }
    current = Rag::CompanionCaseFacts.build(episode).facts.select { |fact| fact.kind == "observation" }.map(&:text)
    assert_includes current, "el LED está encendido"
    assert_includes current, "no veo obstrucción"
    assert current.none? { |text| text.match?(/apagado/i) }

    episode.upsert_check!(
      { "subject" => "la puerta", "status" => "done", "result" => "no veo obstrucción", "operation" => [ "check" ] },
      correlation_id: "seed"
    )
    session = Struct.new(:conversation_history).new([
      { "role" => "user", "content" => "El LED está apagado y no veo obstrucción.", "correlation_id" => "seed" }
    ])
    presented = Rag::CompanionCaseFacts.build(episode, session: session).facts.map(&:text).join("\n")
    assert_includes presented, "el LED está encendido"
    assert_includes presented, "no veo obstrucción"
    assert_not_includes presented.downcase, "apagado"
  end

  test "two qualified leds stay unchanged when the correction does not name one" do
    episode = open_episode
    stored = [ "El LED 7 está apagado", "El LED 5 está apagado" ]
    stored.each { |text| episode.append_observation!(text, correlation_id: "seed") }
    turn = "Corrijo un dato: el LED está encendido, no apagado."

    with_owner { settle(episode, correct_observation(nil), turn) }

    assert_equal stored, episode.observations.pluck("text")
  end

  test "an ambiguous state correction leaves both stored observations" do
    episode = open_episode
    stored = [ "el sensor de puerta está apagado", "el indicador de piso está apagado" ]
    stored.each { |text| episode.append_observation!(text, correlation_id: "seed") }
    turn = "Corrijo un dato: está encendido, no apagado."

    with_owner { settle(episode, correct_observation(nil), turn) }

    assert_equal stored, episode.observations.pluck("text")
  end

  test "a level correction replaces por arriba and keeps the no-code observation" do
    episode = open_episode
    episode.append_observation!("No aparece código de falla", correlation_id: "seed")
    episode.append_observation!("2 o 3 cm por arriba del nivel", correlation_id: "seed")
    turn = "Corrijo lo de arriba: queda unos 2 o 3 cm por debajo del nivel."

    with_owner { settle(episode, report_payload([ "2 o 3 cm por debajo del nivel" ]), turn) }

    texts = episode.observations.pluck("text")
    assert_includes texts, "2 o 3 cm por debajo del nivel"
    assert_includes texts, "No aparece código de falla"
    assert texts.none? { |text| text.include?("por arriba") }
  end

  test "a KP-VS reading does not close a pending question about noise intensity" do
    episode = open_episode
    episode.assign_goal!("Se escucha fuerte el motor de tracción durante el viaje", correlation_id: "seed")
    episode.append_observation!("kp-cs es de 2,5", correlation_id: "seed")
    question = "¿El ruido audible es muy elevado?"
    episode.pending_question = Rag::PendingQuestion.coerce(
      "type" => "documented_context",
      "question" => question,
      "targets" => [ { "item" => question } ]
    )
    turn = "El parámetro KP-VS es de 2,5"

    with_owner do
      settle(episode, {
        "move" => "answer_pending",
        "assertions" => [ { "span" => "KP-VS es de 2,5", "act" => "assert", "slot_hint" => "designator" } ],
        "observations" => [],
        "pending_resolution" => "value",
        "clarification_target" => nil
      }, turn)
    end

    assert_equal question, episode.pending_question["question"]
    reading = episode.observations.find { |item| item["text"] == "KP-VS es de 2,5" }
    assert reading, episode.observations.pluck("text").inspect
    assert_nil reading["answers"]
    assert_equal "seed", reading["correlation_id"]
    assert_not_includes episode.observations.pluck("text"), "kp-cs es de 2,5"
  end

  test "the reducer writes no next-check note from the wording of a report" do
    cases = [
      [ nil, "El ascensor quedó detenido y el display marca EA", "new_work", [] ],
      [ "¿Esa desalineación ya se corrigió con el procedimiento de la empresa?",
        "Alineé el trinco y la puerta ahora cierra bien, pero sigo viendo EA en el display", "answer_pending", "complete" ],
      [ "¿ves algún impedimento visible en el recorrido de la puerta?", "El trinco no engancha, se ve desalineado", "answer_pending", "partial" ],
      [ "¿la puerta de cabina se mueve o no se mueve?", "No se mueve", "answer_pending", "complete" ]
    ]
    previous = ENV["FIELD_CHECK_OUTCOME"]
    ENV["FIELD_CHECK_OUTCOME"] = "true"
    cases.each do |question, turn, move, state|
      episode = open_episode
      replies = []
      if question
        episode.pending_question = {
          "type" => "documented_context", "question" => question, "id" => "q1", "targets" => [],
          "parts" => [ { "id" => "p1", "role" => "main", "text" => question } ]
        }
        Rag::AnswerContract.stamp!(episode)
        replies = [ { "question_id" => "q1", "part_id" => "p1", "state" => state, "quote" => turn } ]
      end
      payload = {
        "move" => move, "assertions" => [], "observations" => [ turn ],
        "pending_resolution" => nil, "clarification_target" => nil, "part_replies" => replies
      }
      with_owner { settle(episode, payload, turn) }

      assert_nil episode.next_check_note, turn
    end
  ensure
    ENV["FIELD_CHECK_OUTCOME"] = previous
  end

  test "a fact that answers none of the offered states drops that question" do
    question = "¿La puerta está abierta o cerrada?"
    turn = "La puerta de cabina no termina de cerrar"
    payload = {
      "move" => "answer_pending", "assertions" => [], "observations" => [ turn ],
      "pending_resolution" => "value", "clarification_target" => nil,
      "part_replies" => [ {
        "question_id" => "q1", "part_id" => "p1", "state" => "partial", "quote" => turn,
        "missing" => "abierta o cerrada"
      } ]
    }
    previous = ENV["FIELD_CHECK_OUTCOME"]
    ENV["FIELD_CHECK_OUTCOME"] = "true"
    episode = open_episode
    episode.pending_question = {
      "type" => "documented_context", "question" => question, "id" => "q1", "targets" => [],
      "parts" => [ { "id" => "p1", "role" => "main", "text" => question } ]
    }
    Rag::AnswerContract.stamp!(episode)
    with_owner { settle(episode, payload, turn) }

    assert_nil episode.pending_question
    assert_includes episode.observations.pluck("text"), turn
    assert_match(/No repitas esa elección con otras palabras/, episode.next_check_note)
    assert_no_match(/se mueve|abierta|cerrada/, episode.next_check_note)

    ENV["FIELD_CHECK_OUTCOME"] = "false"
    kept = open_episode
    kept.pending_question = {
      "type" => "documented_context", "question" => question, "id" => "q1", "targets" => [],
      "parts" => [ { "id" => "p1", "role" => "main", "text" => question } ]
    }
    with_owner { settle(kept, payload, turn) }

    assert_equal question, kept.pending_question["question"]
  ensure
    ENV["FIELD_CHECK_OUTCOME"] = previous
  end

  test "a mentioned equipment designator stays when bounded context is dropped" do
    episode = open_episode
    perception = Rag::TurnPerception::Result.new(
      valid: true,
      move: "report",
      observations: [ "la hoja no termina de cerrar" ],
      identities: %w[AX1 BX2 ZX3].map { |span|
        Rag::TurnPerception::Identity.new(
          span: span, act: "mention", kind: "mention", slot: nil, value: span, source: nil, manufacturer: nil
        )
      } + [
        Rag::TurnPerception::Identity.new(
          span: "puerta", act: "mention", kind: "mention", slot: nil, value: "puerta", source: nil, manufacturer: nil
        )
      ],
      checks: [],
      adjustments: [],
      field_rejections: [],
      ambiguities: [],
      correction: Rag::ObservationCorrection.none
    )
    decision = Struct.new(:decision, :pending_question) { def performs_retrieval? = true }.new("ready", nil)
    Rag::WorkContextReducer.apply!(
      episode: episode, perception: perception, decision: decision,
      turn: "AX1 con BX2 y ZX3, la hoja no termina de cerrar", correlation_id: "seed", now: @now
    )

    assert_equal %w[AX1 BX2 ZX3], episode.identifiers.pluck("value")

    reading = open_episode
    mentioned = Rag::TurnPerception::Identity.new(
      span: "7", act: "mention", kind: "mention", slot: nil, value: "7", source: nil, manufacturer: nil
    )
    reading_perception = Rag::TurnPerception::Result.new(
      valid: true, move: "report", observations: [], identities: [ mentioned ],
      checks: [], adjustments: [], field_rejections: [], ambiguities: [],
      correction: Rag::ObservationCorrection.none
    )
    ready = Struct.new(:decision, :pending_question) { def performs_retrieval? = true }.new("ready", nil)
    previous = ENV["FIELD_CHECK_OUTCOME"]
    ENV["FIELD_CHECK_OUTCOME"] = "true"
    Rag::WorkContextReducer.apply!(
      episode: reading, perception: reading_perception, decision: ready,
      turn: "marca 7", correlation_id: "seed", now: @now
    )
    assert_includes reading.observations.pluck("text"), "7"
    ENV["FIELD_CHECK_OUTCOME"] = "false"
    silent = open_episode
    Rag::WorkContextReducer.apply!(
      episode: silent, perception: reading_perception, decision: ready,
      turn: "marca 7", correlation_id: "seed", now: @now
    )
    assert_empty silent.observations
  ensure
    previous.nil? ? ENV.delete("FIELD_CHECK_OUTCOME") : ENV["FIELD_CHECK_OUTCOME"] = previous

    episode.append_identifier!("marco", correlation_id: "seed")
    # Size the reply so that, once excerpts, checks, conflicts and observations
    # are gone, the payload is still over the cap by less than one designator.
    # The non-designator is what yields.
    skeleton = episode.serial_hash.compact
    skeleton.delete("excerpts")
    skeleton.delete("checks")
    skeleton.delete("observations")
    skeleton["conflicts"] = []
    skeleton["replies"] = [ { "id" => "r1", "text" => "" } ]
    overflow = Rag::ActiveEpisode.max_bytes - JSON.generate(skeleton).bytesize
    episode.replies = [ { "id" => "r1", "text" => "x" * (overflow + 40) } ]
    stored = episode.to_h

    assert_equal %w[AX1 BX2 ZX3], stored["identifiers"].pluck("value")
    assert_operator JSON.generate(stored).bytesize, :<=, Rag::ActiveEpisode.max_bytes
  end

  private

  def settle(episode, raw, turn)
    perception = Rag::TurnPerception.build(
      raw, turn: turn, episode: episode, catalog: nil, viewer_account: nil
    )
    decision = Rag::RoutePolicy.call(previous: episode, perception: perception, focus_count: 0, locale: :es)
    Rag::WorkContextReducer.apply!(
      episode: episode, perception: perception, decision: decision,
      turn: turn, correlation_id: "seed", now: @now
    )
    decision
  end

  def open_episode
    Rag::ActiveEpisode.open(correlation_id: "seed", now: @now)
  end

  def seeded_turn_episode
    episode = open_episode
    episode.assign_goal!("El display muestra", correlation_id: "seed")
    episode.write_fact!(
      "fault_code", status: "known", value: "18", source: "user",
      correlation_id: "seed", at: @now.iso8601
    )
    episode.append_rejected!("fault_code", "8")
    episode.append_identifier!("clic", correlation_id: "seed", source: "user")
    [
      "La cabina está detenida cerca de planta 1 y no hay personas dentro",
      "La puerta llega al marco, pero vuelve a abrir",
      "no veo una obstrucción",
      "El LED 7 está apagado",
      "Al pedir cierre se oye un clic, pero no termina de cerrar"
    ].each { |text| episode.append_observation!(text, correlation_id: "seed") }
    episode
  end

  def perception_for(episode, raw, turn)
    Rag::TurnPerception.build(raw, turn: turn, episode: episode, catalog: nil, viewer_account: nil)
  end

  def correction_payload
    {
      "move" => "correct",
      "assertions" => [
        { "span" => "8", "act" => "negate" },
        { "span" => "18", "act" => "assert", "slot_hint" => "fault_code" }
      ],
      "observations" => [],
      "pending_resolution" => nil,
      "clarification_target" => nil
    }
  end

  test "a generic led correction keeps the single retracted qualifier" do
    qualified = Rag::WorkContextReducer.qualify_generic_led(
      "el LED está apagado",
      "El LED de fotocélula está encendido"
    )

    assert_equal "LED de fotocélula está apagado", qualified
    assert_equal "SW4 sigue en OFF", Rag::WorkContextReducer.qualify_generic_led("SW4 sigue en OFF", "El LED de fotocélula está encendido")
  end

  def checks_payload(subject, status, result)
    report_payload([]).merge("checks" => [ { "subject" => subject, "status" => status, "result" => result } ])
  end

  def report_payload(observations, assertions = [])
    {
      "move" => "report",
      "assertions" => assertions,
      "observations" => observations,
      "pending_resolution" => nil,
      "clarification_target" => nil
    }
  end

  def correct_observation(text)
    report_payload(Array(text).compact).merge("move" => "correct")
  end

  def with_owner(&block)
    isolate_env("FIELD_COMPANION_EPISODE_ENABLED", "true") do
      isolate_env("FIELD_COMPANION_TURN_ENABLED", "true") do
        isolate_env("HAIKU_QUERY_ANALYSIS_MODE", "owner", &block)
      end
    end
  end
end
