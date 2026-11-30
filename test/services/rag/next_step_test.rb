# frozen_string_literal: true

require "test_helper"

class Rag::NextStepTest < ActiveSupport::TestCase
  QUESTION = "¿En qué posición quedó la válvula?"
  NEW_QUESTION = "¿Qué mostró el indicador?"
  MESSAGE = "La válvula vibró dos veces. Terminó la prueba. Cesó el ruido."
  MANUAL = { "number" => 1, "document_key" => "manuales/equipo.pdf", "page" => "12", "content" => "Indicador de estado" }.freeze
  BACKING = { "number" => 2, "document" => "Manual Otis", "document_key" => "s3://bucket/otis.pdf", "filename" => "chunk_p42_2.txt",
              "page" => "42", "content" => "Célula fotoeléctrica LRD" }.freeze

  setup do
    @episode = Rag::ActiveEpisode.open(correlation_id: "query:open", now: Time.current)
    install_question
  end

  test "repeating preserves the original wording and both identifiers" do
    decision = select_step('accion="repetir" origen="terreno"', NEW_QUESTION)
    assert decision.repeat?
    assert_nil decision.reason
    assert_equal QUESTION, decision.line
    assert_nil apply(decision)
    assert_equal [ "q1", "p1", QUESTION ], pending_identity
    assert_empty @episode.replies
  end

  test "an unanswered safety check cannot be deferred or closed" do
    @episode.pending_question["purpose"] = "safety"
    defer = select_step('accion="nueva" origen="terreno" aplaza="q1.p1" motivo="La fuente distingue la causa [1]."', NEW_QUESTION)
    assert_equal "cannot_defer_check", defer.reason
    assert defer.repeat?

    close = select_step('accion="cerrar"', nil, diagnosis: cleared)
    assert_equal "closure_not_supported", close.reason
    assert close.repeat?
    assert_empty @episode.replies
  end

  test "an absent oversized or unbacked deferral and a close with an open check repeat" do
    base = 'accion="nueva" origen="terreno" aplaza="q1.p1"'
    [ base, "#{base} motivo=\"La fuente no existe [9].\"", "#{base} motivo=\"#{'a' * 160} [1]\"",
      "#{base} motivo=\"Según [1].\"" ].each_with_index do |attributes, index|
      sources = index == 3 ? [ MANUAL.merge("reference_only" => true) ] : [ MANUAL ]
      decision = select_step(attributes, NEW_QUESTION, sources:)
      assert_equal "unsupported_deferral", decision.reason
      assert decision.repeat?
      assert_equal QUESTION, decision.line
    end
    assert_empty @episode.replies
  end

  test "a cleared test closes an open diagnostic check and leaves it unverified" do
    legacy = with_check_outcome_flag("false") { select_step('accion="cerrar"', nil, diagnosis: cleared) }
    assert legacy.repeat?
    assert_equal "closure_not_supported", legacy.reason

    decision = with_check_outcome_flag("true") { select_step('accion="cerrar"', nil, diagnosis: cleared) }
    assert decision.closes?
    assert_nil decision.reason
    assert_nil apply(decision)
    assert_nil @episode.pending_question
    row = @episode.replies.sole
    assert_equal [ "deferred", "status", "cleared_in_test", "q1", "p1" ], row.values_at("state", "src", "why", "q", "p")
    assert_equal row["id"], Rag::ActiveEpisode.parse(@episode.to_h).replies.sole["id"]
    assert_empty Rag::AnswerContract.required_checks(@episode)
  end

  test "a close that does not fit repeats the open check and leaves the episode" do
    @episode.replies = [ { "id" => "r0", "text" => "x" * 6000 } ]
    decision = with_check_outcome_flag("true") { select_step('accion="cerrar"', nil, diagnosis: cleared) }

    assert decision.repeat?
    assert_equal "budget", decision.reason
    assert_equal QUESTION, @episode.pending_question["question"]
    assert_equal [ "r0" ], @episode.replies.pluck("id")
  end

  test "an accepted documented question is published when the manufacturer is unknown" do
    @episode = Rag::ActiveEpisode.open(correlation_id: "query:open", now: Time.current)
    @episode.frame = unknown_frame
    decision = with_check_outcome_flag("true") { select_step('accion="nueva" origen="terreno"', NEW_QUESTION) }

    assert_nil decision.reason
    assert_equal :new, decision.action
    assert_equal NEW_QUESTION, decision.line
    assert_nil apply(decision)
    reloaded = with_check_outcome_flag("true") { Rag::ActiveEpisode.parse(@episode.to_h) }
    assert_equal "documented_context", reloaded.pending_question["type"]
    assert_equal NEW_QUESTION, reloaded.pending_question["question"]
    assert_equal NEW_QUESTION, decision.publish("La guía no confirma el equipo.", locale: :es).split("\n\n").last
  end

  test "an identity question is stored as its pending when no documented question was accepted" do
    @episode = Rag::ActiveEpisode.open(correlation_id: "query:open", now: Time.current)
    @episode.frame = unknown_frame
    decision = with_check_outcome_flag("true") { select_step(nil, nil) }

    assert_nil decision.reason
    assert_equal :new, decision.action
    assert_equal "manufacturer", decision.pending["type"]
    assert_equal "¿Qué fabricante dice el rótulo del equipo?", decision.line
    assert_nil apply(decision)
    reloaded = with_check_outcome_flag("true") { Rag::ActiveEpisode.parse(@episode.to_h) }
    assert_equal "manufacturer", reloaded.pending_question["type"]
    assert_equal decision.line, reloaded.pending_question["question"]
    assert_includes decision.publish("La guía no confirma el equipo.", locale: :es), reloaded.pending_question["question"]
    stripped = with_check_outcome_flag("false") { Rag::ActiveEpisode.parse(@episode.to_h) }
    assert_nil stripped.pending_question["question"]
    assert_equal "manufacturer", stripped.pending_question["type"]
  end

  test "unknown equipment with several candidates asks for the manufacturer" do
    @episode.frame = {
      "equip" => "unknown", "stage" => "identificacion",
      "cands" => [
        { "uri" => "s3://bucket/a.txt", "page" => 1, "row" => 0 },
        { "uri" => "s3://bucket/b.txt", "page" => 2, "row" => 0 }
      ]
    }
    decision = with_check_outcome_flag("true") { select_step('accion="nueva" origen="terreno"', NEW_QUESTION) }

    assert_equal :new, decision.action
    assert_equal "manufacturer", decision.pending["type"]
    assert_equal "¿Qué fabricante dice el rótulo del equipo?", decision.line
    assert_equal QUESTION, @episode.pending_question["question"]
  end

  test "a deferral records technician offsets and the same part can be deferred only once" do
    @episode.append_observation!("La válvula vibró dos veces", correlation_id: "query:result")
    attributes = 'accion="nueva" origen="terreno" aplaza="q1.p1" evidencia="1" motivo="Prioriza la indicación."'
    decision = with_check_outcome_flag("true") { select_step(attributes, NEW_QUESTION) }
    old = @episode.pending_question.deep_dup

    assert_nil apply(decision)
    assert_equal [ "q2", "p2", NEW_QUESTION ], pending_identity
    row = @episode.replies.sole
    assert_equal %w[deferred technician q1 p1 query:result query:asked], row.values_at("state", "src", "q", "p", "cid", "asked_cid")
    assert_equal "La válvula vibró dos veces", MESSAGE[row["a"]...row["b"]]
    assert_equal row, Rag::ActiveEpisode.parse(@episode.to_h).replies.sole
    assert_equal "already_deferred", apply(decision)
    assert_equal [ row ], @episode.replies

    @episode.pending_question = old
    assert_empty Rag::AnswerContract.open_checks(@episode)
    assert_equal :none, with_check_outcome_flag("true") { select_step(attributes, NEW_QUESTION) }.action
    report = Rag::AnswerContract.apply!(@episode, turn: MESSAGE, correlation_id: "query:later", field: "present", contract: true,
      proposals: [ { "question_id" => "q1", "part_id" => "p1", "state" => "complete", "quote" => MESSAGE, "supersedes" => [ row["id"] ] } ])
    assert_empty report["stored"]
  end

  test "a deferral can point at a literal photo span" do
    photo = Struct.new(:correlation_id, :text) do
      def accepted_observation
        { "visible_text" => [ text ] }
      end

      def observed_labels
        [ text ]
      end

      def reply_span(fragment)
        start = text.index(fragment)
        { a: start, b: start + fragment.length } if start
      end
    end.new("photo:result", "El índice está en rojo.")
    attributes = 'accion="nueva" origen="terreno" aplaza="q1.p1" evidencia="1" motivo="La foto distingue el estado."'
    decision = with_check_outcome_flag("true") { select_step(attributes, NEW_QUESTION, photo:) }
    assert_nil apply(decision)

    row = Rag::ActiveEpisode.parse(@episode.to_h).replies.sole
    assert_equal [ "photo", "photo:result", 0, "El índice está en rojo.".length ], row.values_at("src", "photo_cid", "a", "b")
  end

  test "a valid clear result can close only after the check is settled" do
    @episode.replies = [ { "id" => "r1", "q" => "q1", "p" => "p1", "state" => "complete", "cid" => "query:result", "a" => 0, "b" => 25 } ]
    assert_equal :none, select_step('accion="cerrar"', nil).action
    assert_equal :close, select_step('accion="cerrar"', nil, diagnosis: cleared).action
    assert_equal :close, select_step(nil, nil, diagnosis: cleared).action
    assert_equal "closure_not_supported", select_step('accion="cerrar"', NEW_QUESTION, diagnosis: cleared).reason
    assert_nil apply(select_step('accion="cerrar"', nil, diagnosis: cleared))
    assert_nil @episode.pending_question
    assert_equal "complete", @episode.replies.sole["state"]
  end

  test "an evidence index that is not in the offer is an unsupported deferral" do
    @episode.append_observation!("La válvula vibró dos veces", correlation_id: "query:result")
    decision = select_step('accion="nueva" origen="terreno" aplaza="q1.p1" evidencia="4" motivo="No está en la lista."', NEW_QUESTION)
    assert_equal "unsupported_deferral", decision.reason
    assert decision.repeat?
    assert_empty @episode.replies
  end

  test "the legacy route still accepts a literal fragment in the reason" do
    attributes = 'accion="nueva" origen="terreno" aplaza="q1.p1" motivo="Prioriza «La válvula vibró dos veces»."'
    decision = with_check_outcome_flag("false") { select_step(attributes, NEW_QUESTION) }
    assert_nil decision.reason
    assert_equal [ "technician", 0, "La válvula vibró dos veces".length ], decision.deferral.values_at("src", "a", "b")
  end

  test "an instructed action replaces the open check and that question is the one saved" do
    question = "¿Qué tensión obtiene?"
    prose = Rag::FollowupQuestion.prose_field("Mida el punto con la puerta cerrada.\n\n#{question}")
    assert_equal question, prose.question
    assert_equal "nueva", prose.action
    assert_equal "Mida el punto con la puerta cerrada.", prose.body
    field = Rag::FollowupQuestion.extract(%(<seguimiento accion="nueva" origen="terreno">#{question}</seguimiento>))
    blocked = select_step('accion="nueva" origen="terreno"', question)
    assert blocked.repeat?
    assert_equal QUESTION, blocked.line

    decision = with_check_outcome_flag("true") { step_for(field, prose: true) }
    assert_nil decision.reason
    assert_equal :new, decision.action
    assert_equal question, decision.line
    assert_equal question, decision.pending["question"]
    assert_equal QUESTION, @episode.pending_question["question"]
    assert_nil apply(decision)
    assert_equal question, @episode.pending_question["question"]
    assert_equal question, decision.publish("Mida el punto con la puerta cerrada.", locale: :es).split("\n\n").last
  end

  test "a safety check is not replaced by an instructed action" do
    @episode.pending_question["purpose"] = "safety"
    question = "¿Qué tensión obtiene?"
    field = Rag::FollowupQuestion.extract(%(<seguimiento accion="nueva" origen="terreno">#{question}</seguimiento>))
    decision = step_for(field, prose: true)

    assert decision.repeat?
    assert_equal QUESTION, decision.line
    assert_equal QUESTION, @episode.pending_question["question"]
  end

  test "an unknown reply closes a diagnostic pending and a safety one stays open" do
    reply = { "id" => "r1", "q" => "q1", "p" => "p1", "state" => "unknown", "cid" => "query:result", "a" => 0, "b" => 8, "purpose" => "diagnostic" }
    @episode.replies = [ reply ]
    closed = with_check_outcome_flag("true") { select_step(nil, nil) }
    assert closed.closes?
    assert_nil closed.line
    assert_nil apply(closed)
    assert_nil @episode.pending_question

    @episode = Rag::ActiveEpisode.open(correlation_id: "query:open", now: Time.current)
    install_question
    @episode.pending_question["purpose"] = "safety"
    @episode.replies = [ reply.merge("purpose" => "safety") ]
    held = select_step(nil, nil)
    assert held.repeat?
    assert_equal QUESTION, held.line
  end

  test "an observation that already answers the pending closes it" do
    @episode.append_observation!(
      "Quedó abierta", correlation_id: "query:result",
      answers: { "q" => QUESTION, "t" => [ { "item" => "válvula" } ], "r" => "yes" }
    )
    decision = with_check_outcome_flag("true") { select_step(nil, nil) }
    assert decision.closes?
    assert_nil decision.line
    assert_nil apply(decision)
    assert_nil @episode.pending_question

    repeated = with_check_outcome_flag("false") do
      @episode.pending_question = { "type" => "documented_context", "question" => QUESTION, "targets" => [], "purpose" => "diagnostic" }
      Rag::AnswerContract.stamp!(@episode)
      select_step(nil, nil)
    end
    assert repeated.repeat?
    assert_equal QUESTION, repeated.line
  end

  test "a question already past the budget stays when it is the one being published" do
    @episode.observations = [ { "text" => "o" * 5000, "correlation_id" => "query:open" } ]
    @episode.pending_question = { "type" => "documented_context", "question" => QUESTION, "targets" => [] }
    replacement = { "type" => "documented_context", "question" => NEW_QUESTION, "targets" => [] }

    assert_nil with_check_outcome_flag("true") {
      Rag::ActiveEpisodeTurn.install_pending!(@episode, replacement, "query:result", decided: true)
    }
    assert_equal NEW_QUESTION, @episode.pending_question["question"]

    fitting = Rag::ActiveEpisode.open(correlation_id: "query:open", now: Time.current)
    fitting.pending_question = { "type" => "documented_context", "question" => QUESTION, "targets" => [] }
    huge = { "type" => "documented_context", "question" => "¿#{'x' * 5000}?", "targets" => [] }
    assert_equal "pending_overflow", with_check_outcome_flag("true") {
      Rag::ActiveEpisodeTurn.install_pending!(fitting, huge, "query:result", decided: true)
    }
    assert_equal QUESTION, fitting.pending_question["question"]
  end

  test "the captured diagnostic deferral makes room for the replacement without losing current evidence" do
    fixture, episode, field = with_check_outcome_flag("true") { captured_overflow }
    cid = fixture.fetch("correlation_id")
    old_pending = episode.pending_question.deep_dup
    decision = with_check_outcome_flag("true") { captured_step(fixture, episode).call(field) }

    assert_equal :new, decision.action
    assert_nil decision.reason
    assert_equal field.question, decision.line
    assert_equal old_pending, episode.pending_question, "decision must leave the episode untouched"

    with_check_outcome_flag("true") do
      result = Rag::ActiveEpisodeTurn.apply_assistant(state: episode, text: decision.publish(field.body, locale: :es),
        correlation_id: cid, next_step: decision, now: Time.iso8601(fixture.dig("state", "updated_at")))
      reloaded = Rag::ActiveEpisode.parse(result.state, now: Time.iso8601(result.state.fetch("updated_at")))

      assert_nil result.reason
      assert_equal field.question, reloaded.pending_question["question"]
      assert_operator JSON.generate(result.state).bytesize, :<=, Rag::ActiveEpisode::FRAME_MAX_BYTES
      assert_equal fixture.dig("state", "observations"), reloaded.observations
      assert_equal fixture.dig("state", "checks"), reloaded.checks
      assert_equal %w[r2 r4 r5], reloaded.replies.pluck("id")
      assert_equal %w[deferred deferred deferred], reloaded.replies.pluck("state")
      assert_equal %w[q5 p5], [ reloaded.pending_question["id"], reloaded.pending_question.dig("parts", 0, "id") ]
    end

    with_check_outcome_flag("false") do
      legacy = Rag::ActiveEpisode.parse(fixture.fetch("state"), now: Time.iso8601(fixture.dig("state", "updated_at")))
      before = legacy.serial_hash.deep_dup
      assert_equal "pending_overflow", Rag::ActiveEpisodeTurn.apply_next_step!(legacy, decision, cid)
      assert_equal before, legacy.serial_hash
      assert_equal 4096, Rag::ActiveEpisode.max_bytes
    end
  end

  test "a validated deferral without room for the replacement does not repeat the old check" do
    with_check_outcome_flag("true") do
      fixture, episode, field = captured_overflow
      episode.replies = episode.replies.reject { |row| %w[r1 r3].include?(row["id"]) }
      episode.observations << { "text" => "o" * 120, "correlation_id" => "query:earlier" }
      prior = episode.pending_question.fetch("question")
      decision = captured_step(fixture, episode).call(field)

      assert_equal :none, decision.action
      assert_equal "pending_overflow", decision.reason
      assert_nil decision.pending
      assert_not_includes decision.publish(field.body, locale: :es), prior
      assert_nil Rag::ActiveEpisodeTurn.apply_next_step!(episode, decision, fixture.fetch("correlation_id"))
      assert_nil episode.pending_question
      assert_equal %w[deferred deferred deferred], episode.replies.pluck("state")
      assert_operator JSON.generate(episode.serial_hash.compact).bytesize, :<=, Rag::ActiveEpisode::FRAME_MAX_BYTES
    end
  end

  test "a new question uses the guard for citable sources and defaults to diagnostic" do
    @episode.clear_pending!
    refused = select_step('accion="nueva" origen="manual" fuente="9"', NEW_QUESTION)
    assert_equal "source_not_citable", refused.reason
    assert_nil refused.pending

    accepted = select_step('accion="nueva" origen="manual" fuente="1" motivo="Distingue el estado pendiente."', NEW_QUESTION)
    assert_equal :new, accepted.action
    assert_equal "diagnostic", accepted.pending.fetch("purpose")
    assert_equal "Distingue el estado pendiente.", accepted.pending.fetch("why")
    assert_equal "#{NEW_QUESTION} [1]", accepted.line
  end

  # Otis T5, live 20261127T152201Z (query:c1354c60…): the decided question
  # was stored from the question alone, so a question published right after
  # a paragraph that cites [2] kept targets: [].
  test "a new question published after a cited paragraph keeps the source that paragraph cites" do
    @episode.clear_pending!
    cited = BACKING
    prose = "Según su reporte, la puerta cerró por completo.\n\nMi lectura: la reapertura no quedó verificada. La célula LRD [2]."
    decision = with_check_outcome_flag("true") { select_step('accion="nueva" origen="terreno"', NEW_QUESTION, sources: [ MANUAL, cited ]) }
    assert_equal [], decision.pending["targets"], "the decision is taken before the prose is final, from the question"

    backed = decision.backed_by(prose, sources: [ MANUAL, cited ], locale: :es)
    assert_equal NEW_QUESTION, backed.line
    assert_equal [ { "item" => "Manual Otis", "document_key" => "s3://bucket/otis.pdf", "filename" => "chunk_p42_2.txt", "page" => "42" } ],
      backed.pending["targets"]
    assert_equal decision.pending.except("targets"), backed.pending.except("targets")
    assert_equal backed.publish(prose, locale: :es), "#{prose}\n\n#{NEW_QUESTION}"

    assert_nil apply(backed)
    reloaded = with_check_outcome_flag("true") { Rag::ActiveEpisode.parse(@episode.to_h) }
    assert_equal backed.pending["targets"], reloaded.pending_question["targets"]
    assert_equal [ "q2", "p2" ], [ reloaded.pending_question["id"], reloaded.pending_question.dig("parts", 0, "id") ]
  end

  # Thyssen T3, 20261127T170944Z: a question backed by two sources overflowed
  # a full episode, install_pending! refused it and the answered pending stayed.
  test "backing keeps as many sources as the episode has room for, down to none" do
    @episode.clear_pending!
    first = BACKING.merge("number" => 1, "filename" => "chunk_p7_1.txt", "page" => "7")
    sources = [ first, BACKING ]
    prose = "Resultado: la puerta cerró.\n\nMi lectura: queda abierto según el manual [1][2]."
    with_check_outcome_flag("true") do
      decision = select_step('accion="nueva" origen="terreno"', NEW_QUESTION, sources: sources)
      assert_equal 2, decision.backed_by(prose, sources:, locale: :es).pending["targets"].size, "room for both"

      size = lambda do |targets|
        fork = @episode.fork
        Rag::ActiveEpisodeTurn.apply_next_step!(fork, decision.with(pending: decision.pending.merge("targets" => targets)), "query:result")
        JSON.generate(fork.serial_hash.compact).bytesize
      end
      fill = lambda do |room_for|
        @episode.observations = [ { "text" => "o" * 10, "correlation_id" => "query:open" } ]
        pad = Rag::ActiveEpisode.max_bytes - size.call(decision.backed_by(prose, sources:, locale: :es).pending["targets"].first(room_for))
        @episode.observations = [ { "text" => "o" * (10 + pad), "correlation_id" => "query:open" } ]
      end

      fill.call(1)
      one = decision.backed_by(prose, sources:, locale: :es, episode: @episode, correlation_id: "query:result")
      assert_equal 1, one.pending["targets"].size
      assert_equal first["filename"], one.pending["targets"].first["filename"]
      assert_nil apply(one)

      fill.call(0)
      none = decision.backed_by(prose, sources:, locale: :es, episode: @episode, correlation_id: "query:result")
      assert_same decision, none
      assert_nil apply(none)
    end
  end

  # The episode stored after Thyssen B T3 of 20261127T170944Z (4158 of 4608
  # bytes, the answered q2 still pending) and the question that turn published.
  test "the real Thyssen T3 episode takes the new question with the sources that fit" do
    state = JSON.parse(file_fixture("field_companion/thyssen_b_live_20261127T170944Z_t3_episode.json").read)
    doc = "THYSSEN (Manual de Maniobra Universal con MCINV4)"
    base = "s3://multimodal-source-destination/bulk_chunks/3/e32b956e25df4bc2dea0d200f5f25bb34750"
    sources = [ [ 1, 24, "chunk_p24_1.txt" ], [ 4, 25, "chunk_p25_2.txt" ] ].map do |number, page, file|
      { "number" => number, "document" => doc, "document_key" => "#{base}/#{file}", "filename" => doc, "page" => page.to_s, "content" => "x" }
    end
    line = "¿Qué código de estado muestra el display junto con EA, por ejemplo 02, 04 u otro?"
    prose = "Resultado: la puerta cierra.\n\nPara BKF, el manual indica algo [1], y el código 04 corresponde a algo [1][4]."
    pending = { "type" => "documented_context", "question" => line, "targets" => [], "purpose" => "diagnostic", "why" => "w" * 160 }
    decision = Rag::NextStep::Decision.new(:new, pending, line, nil, nil)

    with_check_outcome_flag("true") do
      episode = Rag::ActiveEpisode.parse(state, now: Time.iso8601(state.fetch("updated_at")))
      assert_equal "ep_4df492bf7fa67ac9", episode.episode_id
      all = decision.backed_by(prose, sources:, locale: :es)
      assert_equal 2, all.pending["targets"].size
      assert_equal "pending_overflow", Rag::ActiveEpisodeTurn.apply_next_step!(episode.fork, all, "query:result"),
        "with both sources this episode refuses the question, as it did live"

      backed = decision.backed_by(prose, sources:, locale: :es, episode: episode, correlation_id: "query:result")
      assert_operator backed.pending["targets"].size, :<, 2
      assert_nil Rag::ActiveEpisodeTurn.apply_next_step!(episode, backed, "query:result")
      assert_equal line, episode.pending_question["question"], "the stored pending is the published question"
    end
  end

  test "backing does not invent a source when the paragraph before the question cites none" do
    @episode.clear_pending!
    decision = with_check_outcome_flag("true") { select_step('accion="nueva" origen="terreno"', NEW_QUESTION, sources: [ MANUAL, BACKING ]) }
    sources = [ MANUAL, BACKING ]
    cited_before_that = "La célula LRD [2].\n\nNo se verificó DCL."
    reference_only = [ MANUAL, BACKING.merge("reference_only" => true) ]

    assert_same decision, decision.backed_by("Sin cita en el cuerpo.", sources:, locale: :es)
    assert_same decision, decision.backed_by(cited_before_that, sources:, locale: :es), "only the adjacent paragraph backs it"
    assert_same decision, decision.backed_by("La célula LRD [2].", sources: reference_only, locale: :es)
    assert_same decision, decision.backed_by("La célula LRD [9].", sources:, locale: :es)
  end

  test "backing leaves a question that cites, a repeat and a close as they were" do
    prose = "La célula LRD [2]."
    own_source = BACKING.merge("number" => 1, "filename" => "chunk_p7_1.txt", "page" => "7")
    sources = [ own_source, BACKING ]
    @episode.clear_pending!
    own = with_check_outcome_flag("true") do
      select_step('accion="nueva" origen="manual" fuente="1" motivo="Distingue el estado pendiente."', NEW_QUESTION, sources:)
    end
    assert_equal [ "chunk_p7_1.txt" ], own.pending["targets"].pluck("filename")
    assert_same own, own.backed_by(prose, sources:, locale: :es)

    @episode = Rag::ActiveEpisode.open(correlation_id: "query:open", now: Time.current)
    install_question
    repeat = select_step('accion="repetir" origen="terreno"', NEW_QUESTION, sources:)
    assert repeat.repeat?
    assert_same repeat, repeat.backed_by(prose, sources:, locale: :es)

    @episode.replies = [ { "id" => "r1", "q" => "q1", "p" => "p1", "state" => "complete", "cid" => "query:result", "a" => 0, "b" => 25 } ]
    close = select_step('accion="cerrar"', nil, diagnosis: cleared, sources:)
    assert close.closes?
    assert_same close, close.backed_by(prose, sources:, locale: :es)
  end

  test "the published answer and the saved pending agree in both FIELD_CHECK_OUTCOME modes" do
    @episode.clear_pending!
    sources = [ MANUAL, BACKING ]
    prose = "El 0102 se describe en el manual [1].\n\nMi lectura: la reapertura no quedó verificada. La célula LRD [2]."
    decision = with_check_outcome_flag("true") { select_step('accion="nueva" origen="terreno"', NEW_QUESTION, sources:) }
    service = BedrockRagService.allocate

    with_check_outcome_flag("true") do
      result = { answer: prose }
      service.send(:publish_next_step!, result, decision, citations: [], question: nil, passages: nil, locale: :es, sources: sources)

      assert_equal "#{prose}\n\n#{NEW_QUESTION}", result[:answer]
      assert_equal result[:next_step].pending, result[:pending_question]
      assert_equal [ "chunk_p42_2.txt" ], result[:pending_question]["targets"].pluck("filename")
      assert_equal :answered, result[:route_outcome]
    end

    # Flag off never builds a NextStep: the route that writes this stays the
    # previous one, which is not touched.
    with_check_outcome_flag("false") do
      assert_nil service.send(:case_next_step, @episode, nil, "query:result", :es, technician_texts: [ MESSAGE ])
    end
  end

  private

  def captured_overflow
    fixture = JSON.parse(file_fixture("field_companion/otis_29_live_20261127T204939Z_t5_episode.json").read)
    state = fixture.fetch("state")
    episode = Rag::ActiveEpisode.parse(state, now: Time.iso8601(state.fetch("updated_at")))
    [ fixture, episode, Rag::FollowupQuestion.extract(fixture.fetch("draft")) ]
  end

  def captured_step(fixture, episode)
    Rag::NextStep.new(episode:, outcome: nil, diagnosis: nil, sources: [], technician_texts: [ fixture.fetch("message") ],
      photo_context: nil, correlation_id: fixture.fetch("correlation_id"), locale: :es)
  end

  def select_step(attributes, text, diagnosis: nil, sources: [ MANUAL ], photo: nil, prose: false)
    field = Rag::FollowupQuestion.extract("<seguimiento #{attributes}>#{text}</seguimiento>") if attributes
    step_for(field, diagnosis:, sources:, photo:, prose:)
  end

  def step_for(field, diagnosis: nil, sources: [ MANUAL ], photo: nil, prose: false)
    Rag::NextStep.new(episode: @episode, outcome: nil, diagnosis:, sources:, technician_texts: [ MESSAGE ],
      photo_context: photo, correlation_id: "query:result", locale: :es).call(field, prose:)
  end

  def install_question
    @episode.pending_question = { "type" => "documented_context", "question" => QUESTION,
      "targets" => [], "purpose" => "diagnostic", "why" => "Distingue la posición.", "asked_cid" => "query:asked" }
    Rag::AnswerContract.stamp!(@episode)
  end

  def apply(decision)
    with_check_outcome_flag("true") { Rag::ActiveEpisodeTurn.apply_next_step!(@episode, decision, "query:result") }
  end

  def unknown_frame
    {
      "equip" => "unknown", "stage" => "identificacion",
      "cands" => [
        { "uri" => "s3://bucket/a.txt", "page" => 1, "row" => 0 },
        { "uri" => "s3://bucket/b.txt", "page" => 2, "row" => 0 }
      ]
    }
  end

  def cleared
    Rag::DiagnosticTurn.parse({ "status" => "cleared_in_test", "symptom" => "Cesó el ruido", "test" => "Terminó la prueba" }, turn: MESSAGE)
  end

  def pending_identity
    pending = @episode.pending_question
    [ pending["id"], pending.dig("parts", 0, "id"), pending["question"] ]
  end
end
