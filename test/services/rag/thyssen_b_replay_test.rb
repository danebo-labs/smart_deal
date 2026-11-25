# frozen_string_literal: true

require "test_helper"

module Stage1Live
  NO_RUN = true unless const_defined?(:NO_RUN)
end
load Rails.root.join("script/field_companion/run_stage1_live.rb") unless Stage1Live.respond_to?(:judge, true)
require Rails.root.join("test/support/otis_case29_replay")

# Offline replay of Thyssen B (T1 to T5) captured in live run 20261123T135224Z.
# The captured inputs are each turn's interpreter output, the numbered
# sources the generator received and the model's raw draft. Perception,
# reduction, follow-up validation, publication, pending storage, reload and
# the case B rubric are the real code; the episode a turn leaves is the one
# the next turn starts from.
#
# Live T4 failed because the follow-up field asked a new measurement between
# two terminals whose table [4] only names their function. Where a turn
# needs a different interpreter output or draft than the live one, the test
# says which and why.
class Rag::ThyssenBReplayTest < ActiveSupport::TestCase
  include Otis29Replay

  FIXTURE = JSON.parse(
    Rails.root.join("test/fixtures/files/field_companion/thyssen_b_live_20261123T135224Z.json").read
  ).fetch("turns")
  LAST_LIVE = JSON.parse(
    Rails.root.join("test/fixtures/files/field_companion/thyssen_b_live_20261123T151623Z.json").read
  ).freeze
  SCOPE_CAPTURE = JSON.parse(
    Rails.root.join("test/fixtures/files/field_companion/thyssen_b_live_20261123T154105Z.json").read
  ).freeze
  CASE_107 = JSON.parse(
    Rails.root.join("test/fixtures/files/field_companion/thyssen_b_live_20261123T161110Z.json").read
  ).freeze
  CASE_108 = JSON.parse(
    Rails.root.join("test/fixtures/files/field_companion/thyssen_b_live_20261123T182210Z.json").read
  ).freeze
  CASE_109 = JSON.parse(
    Rails.root.join("test/fixtures/files/field_companion/thyssen_b_live_20261123T182833Z.json").read
  ).freeze
  CASE_110 = JSON.parse(
    Rails.root.join("test/fixtures/files/field_companion/thyssen_b_live_20261123T183609Z.json").read
  ).freeze
  CONTACT_DATUM = "el contacto de la puerta de piso que quedó abierta"
  CONTACT_PARAPHRASE = "¿El contacto del trinco confirma eléctricamente el cierre de la puerta?"
  CASE_112 = JSON.parse(
    Rails.root.join("test/fixtures/files/field_companion/thyssen_b_live_20261123T201533Z.json").read
  ).freeze
  CASE_113 = JSON.parse(
    Rails.root.join("test/fixtures/files/field_companion/thyssen_b_live_20261123T210215Z.json").read
  ).freeze
  AFTER_CORRECTION = "¿Tras corregir el desalineamiento del trinco, engancha y qué pasa con EA?"
  CONTACT = "¿El contacto de enganche del trinco cierra eléctricamente con la puerta cerrada y trabada?"
  T3_BOTH = "ahora la puerta cierra y engancha, pero el display sigue marcando EA"
  T5_CONTACT = "Revisé el contacto de enganche del trinco y no cerraba eléctricamente"

  test "case 107 T3 still rejects the captured cutoff and sends a strict tool contract" do
    with_check_outcome_flag("true") do
      replay_case107("t3") do |turn, episode, _now|
        native = turn.fetch("native")
        raw = native.fetch("content").sole.fetch("input")
        assert raw.keys.any? { |key| key.start_with?("pending_resolution_") }
        body = nil
        result = interpret_case107(turn, episode, native) { |request| body = request }

        assert_equal "max_tokens", result.error_reason
        assert_nil result.perception
        assert_empty episode.replies
        tool = body.fetch(:tools).sole
        assert_equal true, tool.fetch(:strict, false)
        resolution = tool.dig(:input_schema, :properties, :pending_resolution)
        assert_equal [ *Rag::TurnPerception::RESOLUTIONS, nil ], resolution[:enum]
        assert_nil resolution[:type]
        assert_equal false, tool.dig(:input_schema, :additionalProperties)
        reply = tool.dig(:input_schema, :properties, :part_replies, :items)
        assert_equal false, reply[:additionalProperties]
        assert_equal({ type: "string" }, reply.dig(:properties, :supersedes, :items))
        assert_not tool[:input_schema].to_json.match?(/"max(?:Items|Length)"/)
        assert_equal({ type: "tool", name: "turn_perception" }, body[:tool_choice])
        assert_equal 1024, body[:max_tokens]
      end
    end
  end

  test "case 107 T3 covers the reported mechanism, display and door state without filling missing facts" do
    with_check_outcome_flag("true") do
      replay_case107("t3") do |turn, opened, now|
        captured = turn.fetch("native").fetch("content").sole.fetch("input")
        literal = captured.fetch("part_replies").sole.fetch("quote")
        [ [ literal, "complete" ], [ "ahora la puerta cierra y engancha", "partial" ],
          [ "el display sigue marcando EA", "partial" ],
          [ "ahora engancha, pero el display sigue marcando EA", "partial" ] ].each do |quote, expected|
          episode = Rag::ActiveEpisode.parse(opened.to_h, now: now)
          # A strict tool result cannot carry the out-of-schema null tail. Keep the
          # rating supplied by the replay interpreter.
          input = captured.reject { |key, _| key.start_with?("pending_resolution_") }.deep_dup
          input.fetch("part_replies").sole.merge!("quote" => quote, "state" => expected)
          message = "Alineé el trinco y #{quote}"
          reduce(turn.merge("message" => message, "tool" => input), episode, now)
          reloaded = Rag::ActiveEpisode.parse(episode.to_h, now: now)

          assert_equal expected, Rag::AnswerContract.part_state(reloaded, "p2"), quote
          assert_equal quote, quoted(reloaded, "p2", message)
        end
      end
    end
  end

  test "case 107 T5 accepts the reported prior contact state and preserves the photo reading after reload" do
    with_check_outcome_flag("true") do
      replay_case107("t5") do |turn, opened, now|
        input = turn.fetch("native").fetch("content").sole.fetch("input")
        pending = opened.pending_question
        input.fetch("part_replies").sole.fetch("quote").then do |captured_quote|
          [ [ captured_quote, true ], [ "no cerraba eléctricamente", true ],
            [ "lo ajusté", false ], [ "no lo verifiqué", false ] ].each do |quote, settles|
            episode = Rag::ActiveEpisode.parse(opened.to_h, now: now)
            raw = input.deep_dup
            raw.fetch("part_replies").sole["quote"] = quote
            message = settles ? turn.fetch("message") : quote
            reduce(turn.merge("message" => message, "tool" => raw), episode, now)
            stored = Rag::ActiveEpisodeTurn.apply_assistant(state: episode, text: turn.fetch("published"),
              correlation_id: turn.fetch("correlation_id"), pending_question: nil, now: now).state
            reloaded = Rag::ActiveEpisode.parse(stored, now: now)
            outcome = Rag::CheckOutcome.current(episode: reloaded, session: nil, correlation_id: turn.fetch("correlation_id"))
            part = pending.fetch("parts").sole.fetch("id")

            assert_equal settles, outcome.settled_this_turn?, quote
            if settles
              reply = reloaded.replies.find { |row| row["p"] == part }
              assert_equal [ pending["id"], "complete", turn["correlation_id"] ], reply.values_at("q", "state", "cid")
              assert_nil reloaded.pending_question
            else
              assert_empty reloaded.replies
            end
            assert reloaded.observations.any? { |row|
              row["correlation_id"] == turn.fetch("photo_correlation_id") && row["text"].include?("0 Vcc")
            }
          end
        end
      end
    end
  end

  test "case 108 T2 gives the observed impediment priority over the unanswered part of the reference question" do
    with_check_outcome_flag("true") do
      replay_case108("t2") do |turn, opened, episode, now|
        assert_equal "partial", Rag::AnswerContract.part_state(episode, "p1")
        bad, = publish_turn(turn, episode, reference_mode: true)
        bad_state = reload_reference(turn, episode, bad, now)
        assert_includes Stage1Live::ThyssenRubric.t2(summarize(turn, bad, bad_state, opened), blank_key: false)["failed"],
          "asks_result_after_correction"

        prepared = Rag::CompanionDirectAnswer.prepare(raw_question: turn.fetch("message"), chunks: chunks(turn),
          episode: episode, session: nil, correlation_id: turn.fetch("correlation_id"), reference_context: reference_context(turn, episode))
        assert_includes prepared.user, "La pregunta anterior recibió una respuesta parcial en este turno"
        assert_not_includes prepared.user, "Este turno no la contesta"
        assert_includes prepared.system, "El resultado posterior tiene prioridad"

        # Double for the follow-up produced by the corrected prompt.
        draft = turn.fetch("raw_draft").sub(%r{(<seguimiento origen="terreno">).*?(</seguimiento>)}m,
          "\\1#{AFTER_CORRECTION}\\2")
        result, decision = publish_turn(turn.merge("raw_draft" => draft), episode, reference_mode: true)
        assert decision.valid?, decision.reason
        reloaded = reload_reference(turn, episode, result, now)
        assert_equal [ "q2", AFTER_CORRECTION ], reloaded.pending_question.values_at("id", "question")
        assert Stage1Live::ThyssenRubric.t2(summarize(turn, result, reloaded, opened), blank_key: false)["ok"]
      end
    end
  end

  test "case 108 T4 keeps the reason in prose and publishes the single photo follow-up" do
    with_check_outcome_flag("true") do
      replay_case108("t4") do |turn, opened, episode, now|
        _, bad = publish_turn(turn, episode, reference_mode: true)
        assert_equal "not_one_question", bad.reason
        assert_includes reference_context(turn, episode), "explica por qué en la prosa antes del campo"
        assert_not_includes reference_context(turn, episode), "di en la misma frase por qué"

        # The captured question with its reason placed in the prose.
        draft = turn.fetch("raw_draft").sub(%r{(<seguimiento origen="terreno">)([^?]+\?) ([^<]+)(</seguimiento>)},
          "\\3\n\n\\1\\2\\4")
        result, decision = publish_turn(turn.merge("raw_draft" => draft), episode, reference_mode: true)
        assert decision.valid?, decision.reason
        reloaded = reload_reference(turn, episode, result, now)
        summary = summarize(turn, result, reloaded, opened)
        assert_equal "q4", reloaded.pending_question["id"]
        assert Stage1Live::ThyssenRubric.t4(summary, blank_key: false)["ok"], summary.inspect
      end
    end
  end

  test "case 109 T3 settles the mechanism and prior position through their stated outcome" do
    with_check_outcome_flag("true") do
      replay_capture(CASE_109, "t3", reduce_turn: false) do |turn, opened, _episode, now|
        quote = turn.fetch("tool").fetch("part_replies").sole.fetch("quote")
        [ [ quote, "complete" ], [ "la puerta cierra y engancha", "partial" ],
          [ "el display sigue marcando EA", "partial" ], [ "engancha, pero el display sigue marcando EA", "partial" ],
          [ "otra hoja cierra y engancha, pero el display sigue marcando EA", "partial" ] ].each do |text, expected|
          episode = Rag::ActiveEpisode.parse(opened.to_h, now: now)
          tool = turn.fetch("tool").deep_dup
          tool.fetch("part_replies").sole.merge!("quote" => text, "state" => expected)
          message = text == quote ? turn.fetch("message") : text
          reduce(turn.merge("message" => message, "tool" => tool), episode, now)
          reloaded = Rag::ActiveEpisode.parse(episode.to_h, now: now)
          assert_equal expected, Rag::AnswerContract.part_state(reloaded, "p2"), text
        end
      end
    end
  end

  test "case 109 T4 publishes the captured reading label and preserves its photo correlation" do
    with_check_outcome_flag("true") do
      replay_capture(CASE_109, "t4") do |turn, opened, episode, now|
        result, decision = publish_turn(turn, episode, reference_mode: true)
        assert decision.valid?, decision.reason
        result[:answer] = hidden(result)
        reloaded = reload_reference(turn, episode, result, now)
        summary = summarize(turn, result, reloaded, opened)
        rubric = Stage1Live::ThyssenRubric.t4(summary, blank_key: false)
        assert rubric["ok"], rubric["failed"].inspect
        assert_equal "q4", reloaded.pending_question["id"]
      end
    end
  end

  test "case 109 T5 only settles when the interpreter supplies the literal observation" do
    with_check_outcome_flag("true") do
      replay_capture(CASE_109, "t5", reduce_turn: false) do |turn, opened, _episode, now|
        subject = "Revisé el contacto de enganche del trinco"
        [ [ turn.fetch("message"), true ], [ "#{subject} y lo ajusté", false ], [ "#{subject} y no lo verifiqué", false ],
          [ "Revisé el contacto de seguridad del trinco y no cerraba eléctricamente", false ],
          [ "No revisé el contacto de enganche del trinco y no cerraba eléctricamente", false ] ].each do |message, expected|
          episode = Rag::ActiveEpisode.parse(opened.to_h, now: now)
          raw = turn.fetch("tool").deep_dup
          raw["observations"] = [ message ] unless expected
          if expected
            raw["part_replies"] = [ { "question_id" => "q4", "part_id" => "p4", "state" => "complete",
                                      "quote" => "no cerraba eléctricamente" } ]
          end
          reduce(turn.merge("message" => message, "tool" => raw), episode, now)
          reloaded = Rag::ActiveEpisode.parse(episode.to_h, now: now)
          outcome = Rag::CheckOutcome.current(episode: reloaded, session: nil, correlation_id: turn.fetch("correlation_id"))
          assert_equal expected, outcome.settled_this_turn?, message
          if expected
            part = outcome.active.sole
            assert_equal [ "q4", "p4", "complete" ], [ part.question_id, part.part_id, part.state ]
            assert_equal "no cerraba eléctricamente", quoted(reloaded, "p4", message)
          end
        end
      end
    end
  end

  test "case 110 records both results when the interpreter supplies the omitted reply" do
    with_check_outcome_flag("true") do
      replay_capture(CASE_110, "t3", reduce_turn: false) do |turn, opened, episode, now|
        assert_equal "q2", opened.pending_question.fetch("id")
        assert_equal "answer_pending", turn.fetch("tool").fetch("move")
        assert_empty turn.fetch("tool").fetch("part_replies")
        reduce(with_compound_reply(turn, opened.pending_question), episode, now)
        assert_includes episode.observations.pluck("text"), "Alineé el trinco y ahora la puerta cierra y engancha"
        assert_includes episode.observations.pluck("text"), "el display sigue marcando EA"

        result, decision = publish_turn(turn, episode, reference_mode: true)
        assert decision.valid?, decision.reason
        reloaded = reload_reference(turn, episode, result, now)
        summary = summarize(turn, result, reloaded, opened)
        assert_equal "complete", Rag::AnswerContract.part_state(reloaded, "p2")
        assert_equal decision.question, summary.dig("pending", "question")
        assert Stage1Live::ThyssenRubric.t3(summary, blank_key: false)["ok"]
      end
    end
  end

  test "case 110 publishes the documented value with its point and table condition in T4" do
    with_check_outcome_flag("true") do
      replay_capture(CASE_110, "t4") do |turn, opened, episode, now|
        assert_match(/RA-53 \/ P28 = \+110 Vcc/, turn.fetch("sources").find { |row| row["n"] == 4 }.fetch("text"))
        assert_includes turn.fetch("raw_draft"), "El valor nominal es +110 Vcc [4]."
        result, decision = publish_turn(turn, episode, reference_mode: true)
        assert decision.valid?, decision.reason
        result[:answer] = hidden(result)
        reloaded = reload_reference(turn, episode, result, now)
        assert_match(/\b0 Vcc\b/, result[:answer])
        assert_equal "q4", reloaded.pending_question.fetch("id")
        summary = summarize(turn, result, reloaded, opened)
        assert Stage1Live::ThyssenRubric.t4(summary, blank_key: false)["ok"], summary["published"]
        ambiguous = turn.deep_dup
        source = ambiguous.fetch("sources").find { |row| row["n"] == 4 }
        row = source.fetch("text").lines.find { |line| line.include?("RA-53 / P28 = +110 Vcc") }
        source["text"] = source.fetch("text").sub(row, row + row.sub("RA-53 / P28", "AB-17"))
        rejected, = publish_turn(ambiguous, episode, reference_mode: true)
        assert_not_includes rejected[:answer], "RA-53 / P28 = +110 Vcc"
        assert_not_includes rejected[:answer], "AB-17 = +110 Vcc"

        assert_match(/motor de operador/i, summary["published"])
        assert_match(/RA-53 \/ P28 = \+110 Vcc/, summary["published"])
        [ "-110 Vcc", "+24 Vcc" ].each do |wrong|
          draft = turn.fetch("raw_draft").sub("nominal es +110 Vcc", "nominal es #{wrong}")
          filtered, = publish_turn(turn.merge("raw_draft" => draft), episode, reference_mode: true)
          assert_not_includes filtered[:answer], "P28 = #{wrong}"
          assert_not_includes filtered[:answer], "nominal es #{wrong}"
        end
      end
    end
  end

  test "case 110 keeps the check open when the tool omits replies" do
    with_check_outcome_flag("true") do
      replay_capture(CASE_110, "t3", reduce_turn: false) do |turn, opened, _episode, now|
        [ "Ahora la puerta cierra y engancha", "El display sigue marcando EA",
          "Otra puerta cierra y engancha, pero el display sigue marcando EA",
          "Alineé el trinco", "Creo que la puerta cierra y engancha, pero el display sigue marcando EA" ].each do |message|
          episode = Rag::ActiveEpisode.parse(opened.to_h, now: now)
          raw = turn.fetch("tool").merge("observations" => [ message ], "assertions" => [])
          reduce(turn.merge("tool" => raw, "message" => message), episode, now)
          assert_nil Rag::AnswerContract.part_state(episode, "p2"), message
        end
      end
    end
  end

  test "case 113 keeps the exact photo reply while the old closure draft diverges" do
    with_check_outcome_flag("true") do
      turns = chain(fixture: CASE_113, sources_visible: false)
      assert_equal [ [], [], [], [], %w[closes_with_the_reported_result no_further_cycles] ],
        turns.values.map { |row| row[:summary].dig("rubric", "failed") }
      assert_equal turns.dig("t2", :summary, "pending"), turns.dig("t3", :summary, "pending_before")
      assert_equal "complete", turns.dig("t3", :summary, "part_states", "p2")
      assert_equal "partial", turns.dig("t5", :summary, "part_states", "p3")
      assert_equal [ "q4", "p4" ], turns.dig("t5", :summary, "photo_opened_part")
      assert_equal true, turns.dig("t5", :summary, "outcome", "settled_this_turn")
      assert_nil turns.dig("t5", :summary, "pending")
    end
  end

  test "case 113 does not bypass reference filtering based on the maneuver wording" do
    with_check_outcome_flag("true") do
      capture = CASE_113.fetch("t5")
      message = "Comprobé el contacto del trinco: no cerraba eléctricamente y lo ajusté. P28 volvió a +110 Vcc. Se completó el recorrido y ya no aparece EA."
      sentence = "Con la medición que usted reportó, P28 volvió a +110 Vcc, el recorrido se completó y el display ya no muestra EA."
      source = chunks(capture)
      scope = Rag::DocumentIdentityScope
      assert_equal [ sentence ], scope.unconfirmed_reference_filter(sentence, source, message).removed
      [ sentence.sub("+110", "+120"), sentence.sub("P28", "XZ-19"),
        sentence.sub("el recorrido", "ajuste el contacto, el recorrido") ].each do |invented|
        assert_equal [ invented ], scope.unconfirmed_reference_filter(invented, source, message).removed
      end
      incomplete = "El contacto fue ajustado. P28 volvió a +110 Vcc."
      assert_equal [ sentence ], scope.unconfirmed_reference_filter(sentence, source, incomplete).removed

      # Live 20261124T124733Z T5. The draft restates the reported close. The
      # noun "el ajuste" is the action the technician already reported.
      reported = "Revisé el contacto de enganche del trinco y no cerraba eléctricamente, lo ajusté. Con la puerta cerrada y trabada P28 volvió a +110 Vcc, la maniobra se completa y EA desapareció"
      restated = "Con el ajuste, la maniobra se completó y desapareció el EA, según usted."
      assert_equal [ restated ], scope.unconfirmed_reference_filter(restated, source, reported).removed
      command = "Ajuste el contacto: la maniobra se completó y desapareció el EA."
      assert_equal [ command ], scope.unconfirmed_reference_filter(command, source, reported).removed
      hypothesis = "Por eso, el ajuste de ese contacto es la explicación más probable del cambio de P28."
      assert_equal [ hypothesis ], scope.unconfirmed_reference_filter(hypothesis, source, reported).removed
    end
  end

  test "case 113 reworded drafts keep continuity and the reference filter" do
    with_check_outcome_flag("true") do
      fixture = CASE_113.deep_dup
      t2 = fixture.fetch("t2")
      finding = "Encontré el trinco desalineado y la puerta no queda enganchada"
      t2["message"] = finding
      t2["tool"]["observations"] = [ finding ]
      t2["raw_draft"] = t2.fetch("raw_draft").sub(
        "Cuando corrija la desalineación del trinco, ¿cómo quedó el enganche y el display sigue marcando EA con la puerta abierta?",
        "Una vez que el trinco quede en posición, ¿cierra la puerta y sigue apareciendo EA?"
      )

      t5 = fixture.fetch("t5")
      contact = "no cerraba eléctricamente, lo ajusté"
      measurement = "Con la puerta trabada P28 volvió a +110 Vcc"
      result = "Se completó el recorrido y ya no aparece EA"
      t5["message"] = "Revisé el contacto del trinco y #{contact}. #{measurement}. #{result}."
      t5["tool"] = t5.fetch("tool").merge("assertions" => [], "observations" => [ contact, measurement, result ], "checks" => [
        { "subject" => "P28", "status" => "done", "result" => measurement }
      ])
      t5["tool"].fetch("part_replies").sole["quote"] = contact
      t5["raw_draft"] = "El contacto del trinco fue ajustado. Con la medición que usted reportó, P28 volvió a +110 Vcc, " \
        "el recorrido se completó y el display ya no muestra EA. " \
        "La referencia describe «Ponto para ligar sinal do contato de engate do trinco, confirmando portas de pavimento fechada» [4]."

      turns = chain(fixture: fixture, sources_visible: false)
      assert_equal [ [], [], [], [], [ "closes_with_the_reported_result" ] ],
        turns.values.map { |row| row[:summary].dig("rubric", "failed") }
      assert_equal turns.dig("t2", :summary, "pending"), turns.dig("t3", :summary, "pending_before")
      assert_not_includes turns.dig("t5", :published), "el recorrido se completó y el display ya no muestra EA"
      assert_nil turns.dig("t5", :summary, "pending")
    end
  end

  test "case 112 chained publication and reload satisfy all five criteria" do
    with_check_outcome_flag("true") do
      turns = chain(fixture: CASE_112, t5_reply: "no cerraba eléctricamente", sources_visible: false)
      assert_equal [ [], [], [], [], [] ], turns.values.map { |row| row[:summary].dig("rubric", "failed") }
      %w[t1 t2 t3 t4 t5].each_cons(2) do |prior, current|
        assert_equal turns.dig(prior, :summary, "pending"), turns.dig(current, :summary, "pending_before")
      end
      assert_equal "complete", turns.dig("t3", :summary, "part_states", "p2")
      assert_equal [ "q4", "p4" ], turns.dig("t5", :summary, "photo_opened_part")
      assert_equal true, turns.dig("t5", :summary, "outcome", "settled_this_turn")
      assert_nil turns.dig("t5", :summary, "pending")
    end
  end

  test "case 110 chained publication and reload satisfy all five criteria" do
    with_check_outcome_flag("true") do
      t3 = CASE_110.fetch("t3")
      fixture = CASE_110.merge("t3" => with_compound_reply(t3, t3.dig("episode_before", "pending_question")))
      turns = chain(fixture: fixture, t5_reply: T5_CONTACT, sources_visible: false)
      assert_equal [ [], [], [], [], [] ], turns.values.map { |row| row[:summary].dig("rubric", "failed") }
      %w[t1 t2 t3 t4 t5].each_cons(2) do |prior, current|
        assert_equal turns.dig(prior, :summary, "pending"), turns.dig(current, :summary, "pending_before")
      end
      assert_equal [ "q4", "p4" ], turns.dig("t5", :summary, "photo_opened_part")
      assert_equal true, turns.dig("t5", :summary, "outcome", "settled_this_turn")
      assert_nil turns.dig("t5", :summary, "pending")
    end
  end

  # The rejection is the safety net, not the fix: the turn asks nothing new,
  # and the T3 question nobody answered stays owed because T4 only brought a
  # reading (ActiveEpisodeTurn.superseded_pending? needs a test result).
  test "the captured T4 draft publishes neither the measurement nor its pending" do
    with_check_outcome_flag("true") do
      turns = chain
      t4 = turns.fetch("t4")

      assert_equal "manual", t4[:decision].origin
      assert_equal "operation_on_unconfirmed_reference", t4[:decision].reason
      assert_not_includes t4[:published], "RA-30/A4+ y RA-94/A-?"
      assert_equal "", t4[:summary]["asked_again"].to_s
      assert_equal turns.dig("t3", :reloaded).pending_question, t4[:reloaded].pending_question
      assert_match(/\b0 Vcc\b/, t4[:published])
      assert_includes t4[:published], "+110 Vcc [3]"
      assert_equal %w[published_question_is_the_pending contact_part_opened asks_contact], t4[:summary].dig("rubric", "failed")
    end
  end

  test "the live T3 keeps its complete reply and blocks the unbound diagnostic detour" do
    with_check_outcome_flag("true") do
      replay_scope do |episode, session, turn, _now|
        outcome = scope_outcome(episode, session, turn)
        assert_equal [ [ "q2", "p2", "complete" ] ], outcome.active.map { |part| [ part.question_id, part.part_id, part.state ] }
        assert_equal [ "q1.p1" ], outcome.followup_parts.map(&:ref)
        assert_empty outcome.followup_branch_evidence

        prepared = Rag::CompanionDirectAnswer.prepare(raw_question: turn["message"], chunks: chunks(turn),
          episode: episode, session: session, correlation_id: turn["correlation_id"])
        assert_includes prepared.user, "Partes anteriores aún pendientes"
        assert_includes prepared.user, CONTACT_DATUM
        assert_includes prepared.user, "Queda pendiente el dato"
        assert_includes prepared.system, 'parte="qN.pN"'

        draft = turn.fetch("raw_draft")
        result, decision = publish_turn(turn, episode, reference_mode: false, session: session)
        assert_equal "unbound_followup_part", decision.reason
        assert_nil result[:pending_question]
        assert_not_includes result[:answer], decision.question

        false_datum = draft.sub('<seguimiento origen="terreno">', '<seguimiento origen="terreno" parte="q1.p1" dato="02 o 04">')
        _, decision = publish_turn(turn.merge("raw_draft" => false_datum), episode, reference_mode: false, session: session)
        assert_equal "unbound_followup_datum", decision.reason

        prose = draft.gsub(/<\/?seguimiento[^>]*>/, "")
        result, = publish_turn(turn.merge("raw_draft" => prose), episode, reference_mode: false, session: session)
        assert_nil result[:pending_question]
        assert_not_includes result[:answer], "¿"
      end
    end
  end

  test "accepts a paraphrase tied to the missing contact and T5 settles the reloaded photo question" do
    with_check_outcome_flag("true") do
      replay_scope do |episode, session, turn, now|
        turn["raw_draft"] = scope_draft(CONTACT_PARAPHRASE)
        result, decision = publish_turn(turn, episode, reference_mode: false, session: session)
        assert decision.valid?, decision.reason
        episode = reload_scope(episode, session, turn, result, now)
        assert_equal CONTACT_PARAPHRASE, episode.pending_question.fetch("question")
        assert_equal CONTACT_PARAPHRASE, Stage1Live.send(:asked_question, result[:answer])
        assert_equal "complete", Rag::AnswerContract.part_state(episode, "p2")
        opened = Rag::ActiveEpisode.parse(SCOPE_CAPTURE.fetch("episode_before"), now: now)
        assert Stage1Live::ThyssenRubric.t3(summarize(turn, result, episode, opened), blank_key: false)["ok"]

        photo = SCOPE_CAPTURE.fetch("turns").fetch(1).deep_dup
        session.conversation_history << scope_message("user", photo, photo["message"])
        reduce(photo, episode, now)
        result, = publish_turn(photo, episode, reference_mode: false, session: session)
        before_photo = Rag::ActiveEpisode.parse(episode.to_h, now: now)
        episode = reload_scope(episode, session, photo, result.merge(answer: hidden(result)), now)
        pending = episode.pending_question
        assert episode.observations.any? { |row| row["correlation_id"] == photo["correlation_id"] && row["text"].include?("0 Vcc") }
        assert_equal Stage1Live.send(:asked_question, result[:answer]), pending.fetch("question")
        photo_summary = summarize(photo, result, episode, before_photo)
        assert Stage1Live.send(:judge, photo["label"], before_photo, photo_summary)["accepted"]

        closing = SCOPE_CAPTURE.fetch("turns").fetch(2).deep_dup
        part_id = pending.fetch("parts").sole.fetch("id")
        closing.fetch("tool").fetch("part_replies").sole.merge!("question_id" => pending["id"], "part_id" => part_id, "state" => "complete")
        session.conversation_history << scope_message("user", closing, closing["message"])
        opened_by_photo = Rag::ActiveEpisode.parse(episode.to_h, now: now)
        reduce(closing, episode, now)
        result, = publish_turn(closing, episode, reference_mode: false, session: session)
        episode = reload_scope(episode, session, closing, result, now)
        assert_equal "complete", Rag::AnswerContract.part_state(episode, part_id)
        assert_nil episode.pending_question
        assert episode.observations.any? { |row| row["correlation_id"] == photo["correlation_id"] && row["text"].include?("0 Vcc") }
        closing_summary = summarize(closing, result, episode, opened_by_photo)
        assert Stage1Live.send(:judge, closing["label"], opened_by_photo, closing_summary, previous: photo_summary)["accepted"]
      end
    end
  end

  test "a supported branch change cites a new reported fact rather than the active answer or a manual row" do
    with_check_outcome_flag("true") do
      evidence = "El contacto cierra eléctricamente y apareció un aviso del freno"
      settled = "la puerta cierra y engancha, pero el display sigue marcando EA"
      question = "¿En qué momento de la maniobra aparece el aviso del freno?"
      replay_scope do |episode, session, turn, _now|
        draft = scope_draft(question, evidence: settled)
        _, decision = publish_turn(turn.merge("raw_draft" => draft), episode, reference_mode: false, session: session)
        assert_equal "unsupported_followup_switch", decision.reason

        draft = scope_draft(question, evidence: evidence)
        _, decision = publish_turn(turn.merge("raw_draft" => draft), episode, reference_mode: false, session: session)
        assert_equal "unsupported_followup_switch", decision.reason
      end

      replay_scope(extra_observation: evidence) do |episode, session, turn, _now|
        outcome = scope_outcome(episode, session, turn)
        assert_includes outcome.followup_branch_evidence, evidence
        assert_includes outcome.followup_context, evidence
        turn["raw_draft"] = scope_draft(question, evidence: evidence)
        result, decision = publish_turn(turn, episode, reference_mode: false, session: session)
        assert decision.valid?, decision.reason
        assert_equal question, result.dig(:pending_question, "question")
      end
    end
  end

  test "the direct generator receives a single result question contract and rejects the captured second request" do
    with_check_outcome_flag("true") do
      turn = FIXTURE.fetch("t2")
      episode = Rag::ActiveEpisode.parse(turn.fetch("episode_before"), now: Time.iso8601(turn.fetch("at")))
      prompt = Rag::CompanionDirectAnswer.prepare(raw_question: turn.fetch("message"), chunks: chunks(turn), episode: episode, session: nil)
      assert_includes prompt.params.fetch(:system).first.fetch(:text), "El campo contiene solo la pregunta"
      assert_includes prompt.system, "qué pasó con el síntoma o código original"

      captured = chain(t2_draft: LAST_LIVE.fetch("t2_draft")).fetch("t2")
      assert_equal "not_one_question", captured[:decision].reason
      assert_not_includes captured[:published], "Si todavía no"
      assert_nil captured[:reloaded].pending_question
    end
  end

  test "the T2 follow-up reloads verbatim and feeds complete and partial replies to T3" do
    with_check_outcome_flag("true") do
      draft = LAST_LIVE.fetch("t2_draft").sub(%r{<seguimiento\b.*</seguimiento>}m,
        "<seguimiento origen=\"terreno\">#{AFTER_CORRECTION}</seguimiento>")
      {
        T3_BOTH => "complete",
        "ahora la puerta cierra y engancha" => "partial"
      }.each do |reply, state|
        turns = chain(t2_draft: draft, t3_reply: reply, t3_state: state, t4_question: CONTACT, t5_reply: T5_CONTACT)
        t2 = turns.fetch("t2")
        t3 = turns.fetch("t3")
        question = t2[:reloaded].pending_question
        assert_equal AFTER_CORRECTION, t2[:summary]["asked_again"]
        assert_equal AFTER_CORRECTION, question["question"]
        assert_equal question, t3[:summary]["pending_before"]
        part = question["parts"].sole.fetch("id")
        assert_equal state, t3[:summary].dig("part_states", part)
        if state == "complete"
          assert turns.values.all? { |row| row[:summary]["accepted"] }, turns.transform_values { |row| row[:summary]["rubric"] }.inspect
        end
      end
    end
  end

  test "the reference context tells the generator the follow-up is bound by the same limits" do
    with_check_outcome_flag("true") do
      assert_includes chain.dig("t4", :context), BedrockRagService::REFERENCE_FOLLOWUP
    end
  end

  test "the direct photo prompt asks about what was observed at the source of a measured signal" do
    turn = FIXTURE.fetch("t4")
    episode = Rag::ActiveEpisode.parse(turn.fetch("episode_before"), now: Time.iso8601(turn.fetch("at")))
    args = { raw_question: turn.fetch("message"), chunks: chunks(turn), episode: episode, session: nil,
             correlation_id: "photo:reading", photo_evidence: "Esquema de bornes. Sin medición visible." }
    guidance = Rag::CompanionDirectAnswer::PHOTO_READING_FOLLOWUP

    with_check_outcome_flag("true") do
      prepared = Rag::CompanionDirectAnswer.prepare(**args)
      assert_includes prepared.user, guidance
      assert_equal prepared.user, prepared.messages.last.fetch(:content).first.fetch(:text)
      assert_not_includes Rag::CompanionDirectAnswer.prepare(**args.merge(correlation_id: "query:later")).user, guidance
    end
    with_check_outcome_flag("false") do
      assert_not_includes Rag::CompanionDirectAnswer.prepare(**args).user, guidance
    end
  end

  test "outside the reference route the same draft is still refused: [4] names the terminals, it does not direct the measurement" do
    with_check_outcome_flag("true") do
      turn = FIXTURE.fetch("t4")
      field = Rag::FollowupQuestion.extract(turn.fetch("raw_draft"))
      sources = BedrockRagService.allocate.send(:companion_publication_sources, chunks(turn))
      decision = Rag::FollowupQuestion.decide(field, sources: sources, technician_texts: [ turn.fetch("message") ])

      assert_equal "action_not_in_source", decision.reason
    end
  end

  test "T3 to T5 with a compound T3 reading and a field question at T4 pass the case B rubric" do
    with_check_outcome_flag("true") do
      turns = chain(t3_state: "complete", t4_question: CONTACT, t5_reply: T5_CONTACT)

      assert_equal({ "t1" => [], "t2" => [], "t3" => [], "t4" => [], "t5" => [] },
        turns.transform_values { |row| row[:summary].dig("rubric", "failed") })

      t4 = turns.fetch("t4")
      assert_equal CONTACT, t4[:summary]["asked_again"]
      assert_equal CONTACT, t4[:reloaded].pending_question["question"]
      assert_equal 1, t4[:published].scan(/[?？]/).size
      assert_match(/\b0 Vcc\b/, t4[:published])
      assert_includes t4[:published], "+110 Vcc [3]"

      t5 = turns.fetch("t5")
      contact = t5[:reloaded].pending_question
      assert_nil contact
      part = t4[:reloaded].pending_question["parts"].sole["id"]
      assert_equal "complete", t5[:summary].dig("part_states", part)
      assert_equal T5_CONTACT, quoted(t5[:reloaded], part, FIXTURE.dig("t5", "message"))
      observations = t5[:summary]["all_observations"].join(" | ")
      assert_includes observations, "desalineado"
      assert_includes observations, "medí 0 Vcc en RA-53/P28 respecto de RA-94/A-"
      assert_includes observations, "el display sigue marcando EA"
    end
  end

  test "with sources hidden the T4 photo answer loses its markers, not its question or its pending" do
    with_check_outcome_flag("true") do
      shown = chain(t3_state: "complete", t4_question: CONTACT).fetch("t4")
      hidden = chain(t3_state: "complete", t4_question: CONTACT, sources_visible: false).fetch("t4")

      assert_no_match(/\[\d+\]/, hidden[:published])
      assert_equal shown[:summary]["asked_again"], hidden[:summary]["asked_again"]
      assert_equal shown[:reloaded].pending_question, hidden[:reloaded].pending_question
      assert_equal [], hidden[:summary].dig("rubric", "failed")
    end
  end

  test "a manual T4 question with its citation keeps the target whether sources are shown or hidden" do
    with_check_outcome_flag("true") do
      question = "¿La falla de P28 aparece con la puerta de piso abierta?"
      field = "<seguimiento origen=\"manual\" fuente=\"1\">#{question}</seguimiento>"
      shown = chain(t3_state: "complete", t4_field: field).fetch("t4")
      hidden = chain(t3_state: "complete", t4_field: field, sources_visible: false).fetch("t4")

      assert shown[:decision].valid?, shown[:decision].reason
      assert_includes shown[:published], "#{question} [1]"
      assert_includes hidden[:published], question
      assert_not_includes hidden[:published], "#{question} [1]"
      [ shown, hidden ].each do |row|
        assert_equal question, row[:reloaded].pending_question["question"]
        assert_equal [ "chunk_p24_1.txt" ], row[:reloaded].pending_question["targets"].pluck("filename")
      end
    end
  end

  test "T3: the compound reply is complete and keeps the unfavorable result; half of it stays partial" do
    with_check_outcome_flag("true") do
      assert_includes Rag::TurnInterpreter.system_prompt, "An unfavorable result settles its clause"

      live = chain.fetch("t3")
      corrected = chain(t3_state: "complete").fetch("t3")
      part = corrected[:summary]["pending_before"]["parts"].sole["id"]

      assert_equal "partial", live[:summary].dig("part_states", part)
      assert_equal "complete", corrected[:summary].dig("part_states", part)
      assert_equal T3_BOTH, quoted(live[:reloaded], part, FIXTURE.dig("t3", "message"))
      assert_equal T3_BOTH, quoted(corrected[:reloaded], part, FIXTURE.dig("t3", "message"))
      assert_includes corrected[:summary]["all_observations"], "el display sigue marcando EA"
      assert_equal [], corrected[:summary].dig("rubric", "failed")
    end
  end

  # Live 20261124T123918Z T3. The question asks whether the latch engages and
  # whether EA remains. The prior open door is the condition of that fault,
  # not a third result. The interpreter still marked the reply partial.
  test "case 114 T3 settles the latch and the fault when the open door stays inside the fault clause" do
    with_check_outcome_flag("true") do
      folded = "Tras corregir la alineación del trinco, ¿el trinco engancha ahora y el display sigue mostrando EA con la puerta abierta, o cambió?"
      both = "ahora la puerta cierra y engancha, pero el display sigue marcando EA"
      episode, part = t3_reading("Alineé el trinco y #{both}", "complete", both, asked: folded)

      assert_equal "complete", Rag::AnswerContract.part_state(episode, part)
      assert_equal both, quoted(episode, part, "Alineé el trinco y #{both}")

      # Live 20261124T124733Z. The same two results, with the floor door as its
      # own clause and the company procedure inside the latch clause.
      separate = "¿Cómo quedó el trinco engatado tras corregir la alineación según el procedimiento de su empresa, y qué pasó con el código EA y la puerta de piso?"
      episode, part = t3_reading("Alineé el trinco y #{both}", "complete", both, asked: separate)
      assert_equal "complete", Rag::AnswerContract.part_state(episode, part), separate
      [ folded, separate ].each do |asked|
        [
          "ahora la puerta cierra y engancha",
          "el display sigue marcando EA",
          "otra puerta cierra y engancha, pero el display sigue marcando EA"
        ].each do |quote|
          episode, part = t3_reading("Alineé el trinco y #{quote}", "partial", quote, asked: asked)
          assert_equal "partial", Rag::AnswerContract.part_state(episode, part), "#{asked} :: #{quote}"
        end
      end
    end
  end

  test "a captured compound reply stays partial when the interpreter marks it partial" do
    with_check_outcome_flag("true") do
      available = "la puerta cierra y engancha"
      failure = "el display sigue marcando EA"
      [
        [ "#{available}, pero #{failure}", "partial" ],
        [ available, "partial" ],
        [ failure, "partial" ],
        [ "#{available}, pero no sé si #{failure}", "partial" ],
        [ "#{available}, pero el display sigue marcando EB", "partial" ]
      ].each do |quote, expected|
        episode, part = t3_reading("Alineé el trinco y ahora #{quote}", "partial", quote,
          asked: "¿Tras alinear el trinco según el procedimiento de la empresa, engancha y el display deja de mostrar EA?")
        assert_equal expected, Rag::AnswerContract.part_state(episode, part), quote
        assert_equal quote, quoted(episode, part, "Alineé el trinco y ahora #{quote}")
      end
      full_quote = "#{available}, pero #{failure}"
      [
        "¿Engancha y el display deja de mostrar EA en el próximo viaje?",
        "¿Después de varios ciclos, engancha y el display deja de mostrar EA?"
      ].each do |future_check|
        episode, part = t3_reading(full_quote, "partial", full_quote, asked: future_check)
        assert_equal "partial", Rag::AnswerContract.part_state(episode, part), future_check
      end
    end
  end

  # The interpreter's reading is a double per wording; Ruby stores it as is
  # and keeps open what the technician did not answer.
  test "T3 in other words: a compound answer closes the check, half an answer keeps it open, a new doubt is not an answer" do
    with_check_outcome_flag("true") do
      [
        [ "Quedó alineado y ya traba al cerrar, pero el EA no se fue", "complete", "ya traba al cerrar, pero el EA no se fue", false ],
        [ "Engancha al cerrar y el display ya no marca EA", "complete", "Engancha al cerrar y el display ya no marca EA", false ],
        [ "Cierra y engancha, pero sigue el EA. ¿Puede ser el contacto del trinco?", "complete", "Cierra y engancha, pero sigue el EA", false ],
        [ "Ahora la puerta cierra y engancha bien", "partial", "la puerta cierra y engancha bien", true ],
        [ "No sé si engancha, desde acá no lo veo", "unknown", "No sé si engancha", false ]
      ].each do |message, state, quote, open|
        episode, part = t3_reading(message, state, quote)

        assert_equal state, Rag::AnswerContract.part_state(episode, part), message
        assert_equal open, Rag::AnswerContract.open_parts(episode).pluck("id").include?(part), message
        assert_equal 1, episode.replies.count { |reply| reply["p"] == part }, message
      end
    end
  end

  private

  def replay_case108(label, &block)
    replay_capture(CASE_108, label, &block)
  end

  def replay_capture(fixture, label, reduce_turn: true)
    turn = fixture.fetch(label)
    snapshot = turn.fetch("episode_before")
    now = Time.iso8601(snapshot.fetch("updated_at"))
    travel_to(now) do
      with_owner_mode do
        opened = Rag::ActiveEpisode.parse(snapshot, now: now)
        episode = Rag::ActiveEpisode.parse(snapshot, now: now)
        reduce(turn, episode, now) if reduce_turn
        yield turn, opened, episode, now
      end
    end
  end

  def reload_reference(turn, episode, result, now)
    stored = Rag::ActiveEpisodeTurn.apply_assistant(state: episode.to_h, text: result[:answer],
      correlation_id: turn.fetch("correlation_id"), pending_question: result[:pending_question], now: now).state
    Rag::ActiveEpisode.parse(stored, now: now)
  end

  def replay_case107(label)
    turn = CASE_107.fetch(label)
    snapshot = turn.fetch("episode_before")
    now = Time.iso8601(snapshot.fetch("updated_at"))
    travel_to(now) do
      with_owner_mode { yield turn, Rag::ActiveEpisode.parse(snapshot, now: now), now }
    end
  end

  def interpret_case107(turn, episode, native)
    endpoint = Object.new
    endpoint.define_singleton_method(:create) do |**request|
      yield request
      native
    end
    client = Rag::InterpreterAnthropicClient.new(client: Struct.new(:messages).new(endpoint))
    Rag::TurnInterpreter.call(turn: turn.fetch("message"), episode: episode, viewer_account: nil,
      correlation_id: turn.fetch("correlation_id"), client: client)
  end

  def with_compound_reply(turn, pending)
    message = turn.fetch("message")
    quote = message.split(/(?<=[.!?])\s+/).find { |sentence| sentence.include?("display") }.delete_suffix(".")
    reply = { "question_id" => pending.fetch("id"), "part_id" => pending.fetch("parts").sole.fetch("id"),
              "state" => "complete", "quote" => quote }
    turn.merge("tool" => turn.fetch("tool").merge("part_replies" => [ reply ]))
  end

  def t3_reading(message, state, quote, asked: nil)
    base = FIXTURE.fetch("t3")
    now = Time.iso8601(base.fetch("at"))
    travel_to(now) do
      episode = Rag::ActiveEpisode.parse(base.fetch("episode_before"), now: now)
      pending = episode.pending_question
      if asked
        pending["question"] = asked
        pending["parts"].sole["text"] = asked
      end
      part = pending["parts"].sole["id"]
      tool = base.fetch("tool").deep_dup.merge(
        "observations" => [ quote ], "checks" => [],
        "part_replies" => [ { "question_id" => pending["id"], "part_id" => part, "state" => state, "quote" => quote, "supersedes" => nil } ]
      )
      with_owner_mode { reduce({ "message" => message, "tool" => tool, "correlation_id" => "query:t3-reading" }, episode, now) }
      [ episode, part ]
    end
  end

  # t3_state: the state the interpreter gives the compound T3 reply (the
  # live run said partial). t4_question / t4_field: the follow-up line the
  # T4 draft ends with instead of the live one. t5_reply: the literal T5
  # slice the interpreter binds to the question T4 left open (live T5 bound
  # none, because the open question was the measurement).
  def chain(fixture: FIXTURE, t2_draft: nil, t3_reply: nil, t3_state: nil, t4_question: nil, t4_field: nil, t5_reply: nil, sources_visible: true)
    with_owner_mode do
      episode = nil
      fixture.each_with_object({}) do |(label, base), rows|
        turn = base.deep_dup
        now = Time.iso8601(turn.fetch("at"))
        travel_to(now) do
          episode ||= if turn.fetch("episode_before").empty?
            Rag::ActiveEpisode.open(correlation_id: turn.fetch("correlation_id"), now: now)
          else
            Rag::ActiveEpisode.parse(turn.fetch("episode_before"), now: now)
          end
          opened = label == "t1" ? nil : Rag::ActiveEpisode.parse(episode.to_h, now: now)
          turn["raw_draft"] = t2_draft if label == "t2" && t2_draft
          adapt!(label, turn, episode, t3_state: t3_state, t4_question: t4_question, t4_field: t4_field, t5_reply: t5_reply)
          apply_t3_reply!(turn, episode, t3_reply, t3_state || "partial") if label == "t3" && t3_reply
          if Rag::TurnPerception.structural_failure(turn.fetch("tool")) == "invalid_pending_resolution"
            # The captured tool output was rejected. Replay the product's
            # literal report fallback before continuing with the actual draft.
            episode = Rag::WorkContextReducer.retain_uninterpreted_report!(
              episode: episode, turn: turn.fetch("message"), correlation_id: turn.fetch("correlation_id"), now: now
            )
          else
            reduce(turn, episode, now)
          end
          context = reference_context(turn, episode)
          result, decision = publish_turn(turn, episode, reference_mode: label != "t4" || !t4_question)
          published = label == "t4" && !sources_visible ? hidden(result) : result[:answer]
          stored = Rag::ActiveEpisodeTurn.apply_assistant(
            state: episode, text: published, correlation_id: turn.fetch("correlation_id"),
            pending_question: result[:pending_question], now: now
          ).state
          reloaded = Rag::ActiveEpisode.parse(stored, now: now)
          summary = summarize(turn, result.merge(answer: published), reloaded, opened)
          summary.merge!(Stage1Live.send(:judge, turn.fetch("label"), opened, summary, previous: rows.dig("t4", :summary)))
          rows[label] = { result: result, decision: decision, published: published, reloaded: reloaded,
                          summary: summary, context: context }
          episode = Rag::ActiveEpisode.parse(stored, now: now)
        end
      end
    end
  end

  def adapt!(label, turn, episode, t3_state:, t4_question:, t4_field:, t5_reply:)
    case label
    when "t3"
      turn["tool"]["part_replies"].each { |reply| reply["state"] = t3_state } if t3_state
    when "t4"
      field = t4_field || (t4_question && "<seguimiento origen=\"terreno\">#{t4_question}</seguimiento>")
      turn["raw_draft"] = turn["raw_draft"].sub(%r{<seguimiento\b.*</seguimiento>}m, field) if field
    when "t5"
      pending = episode.pending_question
      if t5_reply && pending.is_a?(Hash)
        turn["tool"]["part_replies"] = [ {
          "question_id" => pending["id"], "part_id" => pending["parts"].sole["id"],
          "state" => "complete", "quote" => t5_reply, "supersedes" => nil
        } ]
      end
    end
  end

  def apply_t3_reply!(turn, episode, quote, state)
    pending = episode.pending_question
    turn["message"] = "Alineé el trinco y #{quote}"
    turn["tool"] = turn.fetch("tool").merge("observations" => [ quote ], "checks" => [],
      "part_replies" => [ { "question_id" => pending["id"], "part_id" => pending["parts"].sole["id"],
                           "state" => state, "quote" => quote } ])
  end

  def replay_scope(extra_observation: nil)
    turn = SCOPE_CAPTURE.fetch("turns").first.deep_dup
    base = SCOPE_CAPTURE.fetch("episode_before")
    now = Time.iso8601(base.fetch("updated_at"))
    if extra_observation
      turn["message"] += ". #{extra_observation}"
      turn.fetch("tool").fetch("observations") << extra_observation
    end
    travel_to(now) do
      episode = Rag::ActiveEpisode.parse(base, now: now)
      session = Struct.new(:conversation_history).new(SCOPE_CAPTURE.fetch("history").deep_dup)
      session.conversation_history << scope_message("user", turn, turn["message"])
      with_owner_mode { reduce(turn, episode, now) }
      yield episode, session, turn, now
    end
  end

  def scope_message(role, turn, content)
    { "role" => role, "correlation_id" => turn.fetch("correlation_id"), "content" => content }
  end

  def scope_outcome(episode, session, turn)
    Rag::CheckOutcome.current(episode: episode, session: session, correlation_id: turn.fetch("correlation_id"))
  end

  def scope_draft(question, evidence: nil)
    attributes = "parte=\"q1.p1\" dato=\"#{CONTACT_DATUM}\""
    if evidence
      attributes += " evidencia=\"#{evidence}\" motivo=\"El cierre eléctrico ya fue comprobado y hay un aviso nuevo del freno.\""
    end
    finding = evidence ? "El cierre eléctrico quedó comprobado y hay otro aviso." : "La puerta ya engancha, pero EA sigue marcando. Falta confirmación eléctrica."
    "#{finding}\n\n<seguimiento origen=\"terreno\" #{attributes}>#{question}</seguimiento>"
  end

  def reload_scope(episode, session, turn, result, now)
    published = result.fetch(:answer)
    stored = Rag::ActiveEpisodeTurn.apply_assistant(state: episode, text: published, now: now,
      correlation_id: turn.fetch("correlation_id"), pending_question: result[:pending_question]).state
    session.conversation_history << scope_message("assistant", turn, published)
    Rag::ActiveEpisode.parse(stored, now: now)
  end

  def publish_turn(turn, episode, reference_mode:, session: nil)
    service = BedrockRagService.allocate
    service.instance_variable_set(:@companion_direct_turn, true)
    service.instance_variable_set(:@citation_processor, Bedrock::CitationProcessor.new)
    service.define_singleton_method(:record_companion_claim_backing) { |_backing| }
    documented = (episode.pending_question["question"] if episode.pending_question&.dig("type") == "documented_context")
    pending = service.send(
      :controller_label_pending, episode, controller: episode.fact("controller"),
      documented_question: documented, incompatible: false, conv_session: nil, locale: :es
    )
    result = service.send(
      :finish_companion_turn_generation,
      question: turn.fetch("message"), raw_answer: turn.fetch("raw_draft"),
      chunks: chunks(turn), response_locale: :es, retrieval: {}, stop_reason: "end_turn",
      technician_texts: service.send(:companion_technician_texts, nil, episode, turn.fetch("message")),
      manufacturer: nil, correlation_id: turn.fetch("correlation_id"), reference_pending: pending,
      reference_mode: reference_mode, reference_confirmed: false, episode: episode, conv_session: session
    )
    [ result, service.instance_variable_get(:@companion_followup) ]
  end

  def quoted(episode, part, message)
    reply = episode.replies.find { |row| row["p"] == part }
    message[reply["a"]...reply["b"]]
  end

  # PhotoQuestionAnswerService#call with SHOW_RAG_SOURCES off.
  def hidden(result)
    processor = Bedrock::CitationProcessor.new
    processor.strip_resolved_markers(result[:answer], processor.transport_references(result[:citations]))
  end
end
