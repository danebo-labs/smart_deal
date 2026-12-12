# frozen_string_literal: true

require "test_helper"

class Rag::TurnSpansTest < ActiveSupport::TestCase
  test "numbered offsets distinguish repetitions and include adjacent clauses" do
    turn = "Giró. Giró. Con la compuerta trabada, AX1 abrió y BX2 quedó cerrado."
    spans = Rag::TurnSpans.new(turn)
    repeated = spans.to_prompt.select { |row| row["text"] == "Giró." }.pluck("index")
    assert_equal [ 0, 6 ], repeated.map { |index| spans[index].start }
    pair = spans.to_prompt.find { |row| row["text"] == "AX1 abrió y BX2 quedó cerrado" }
    assert_equal pair["text"], turn[spans[pair["index"]].start...spans[pair["index"]].finish]
    assert_nil spans[-1]
    assert_nil spans[spans.to_prompt.size]
    assert_nil spans["0"]
  end

  test "the numbered schema keeps supplemental evidence optional and leaves the old schema intact" do
    numbered = Rag::TurnPerception.tool_schema(contextual: true)
    assert_equal numbered.fetch(:properties).except(:supersedes, :settled_checks, :prior_test).keys.map(&:to_s), numbered.fetch(:required)
    assert_equal %w[span prior], numbered.dig(:properties, :supersedes, :items, :required)
    assert_equal %w[reply_id relation checks unverified], numbered.dig(:properties, :prior_test, :required)
    assert_empty %i[supersedes prior_test] & Rag::TurnPerception.tool_schema.fetch(:properties).keys
    assert_equal %w[part_id state spans missing], numbered.dig(:properties, :replies, :items, :required)
    assert_equal %w[status symptom_span test_span], numbered.dig(:properties, :symptom, :required)
    assert_empty %i[diagnosis part_replies pending_resolution] & numbered.fetch(:properties).keys
    assert_includes Rag::TurnPerception.tool_schema.fetch(:required), "pending_resolution"
  end

  test "numbered identities reject code fragments and retain the technician's finding" do
    variants = [
      %w[BX27 BX2], %w[A32.4 A32], %w[CF‑05 CF], %w[CF‑05 05], %w[X05 05], %w[AX1+ AX1], %w[RA-53/P28 P28]
    ]
    variants.each do |reported, proposed|
      message = "En el historial figura #{reported}."
      validated = validate(numbered(identities: [ fault_identity(proposed) ]), Rag::TurnSpans.new(message),
        Rag::ActiveEpisode.new, message)

      assert_empty validated.errors, message
      assert_empty validated.payload.fetch("assertions"), message
      assert_equal [ message.delete_suffix(".") ], validated.payload.fetch("observations")
      assert_equal [ "incomplete_identifier" ], validated.field_drops.pluck("reason")
    end
  end

  test "numbered identities copy whole labels with the technician's exact typography" do
    variants = [
      %w[BX27 BX27], %w[A32.4 A32.4], %w[CF‑05 cf-05], %w[AX1+ AX1+], %w[RA-53/P28 RA-53/P28],
      [ "DX  08", "DX 08" ]
    ]
    variants.each do |reported, proposed|
      message = "En el historial figura #{reported}, junto al aviso anterior."
      validated = validate(numbered(identities: [ fault_identity(proposed) ]), Rag::TurnSpans.new(message),
        Rag::ActiveEpisode.new, message)

      assert_empty validated.field_drops, message
      assert_equal reported, validated.payload.fetch("assertions").sole.fetch("span")
      assert_equal [ "En el historial figura #{reported}" ], validated.payload.fetch("observations")
    end
  end

  test "numbered fault evidence is bound to a full occurrence in the selected fragment" do
    message = "Ayer se registró BX2. Hoy se registró BX27."
    spans = Rag::TurnSpans.new(message)
    identity = { "span" => "BX2", "act" => "assert", "fault_evidence_span" => 1 }

    later = validate(numbered(identities: [ identity ]), spans, Rag::ActiveEpisode.new, message)
    earlier = validate(numbered(identities: [ identity.merge("fault_evidence_span" => 0) ]), spans, Rag::ActiveEpisode.new, message)

    assert_nil later.payload.fetch("assertions").sole["slot_hint"]
    assert_equal "fault_code", earlier.payload.fetch("assertions").sole.fetch("slot_hint")
    assert_equal [ "Ayer se registró BX2" ], earlier.payload.fetch("observations")
  end

  test "unbranded semantic replies keep the model's state and the selected evidence" do
    variants = [
      [ "¿Ocurre solo la primera vez y luego funciona?", "Solo la primera vez.", "complete" ],
      [ "¿Pudo comprobar AX1 y BX2?", "No verifiqué AX1 ni BX2.", "unknown" ],
      [ "Con la compuerta trabada, ¿cómo quedaron AX1 y BX2?", "Con la compuerta trabada, AX1 abrió y BX2 quedó cerrado.", "complete" ],
      [ "¿AX1 quedó abierto o cerrado?", "AX1 no cerró.", "complete" ],
      [ "¿AX1 quedó abierto o cerrado?", "Moví AX1 y quedó cerrado.", "complete" ],
      [ "¿AX1 quedó abierto o cerrado?", "Moví BX2 y quedó cerrado.", nil ]
    ]

    variants.each do |question, text, state|
      episode = open_episode(question)
      spans = Rag::TurnSpans.new(text)
      payload = numbered(replies: [ { "part_id" => "p1", "state" => state || "unanswered",
                                     "spans" => (state ? [ 0 ] : []), "missing" => [] } ])
      validated = validate(payload, spans, episode, text)
      assert_empty validated.errors, text
      store(episode, text, validated)
      reloaded = Rag::ActiveEpisode.parse(episode.to_h)
      assert_equal state, Rag::AnswerContract.part_state(reloaded, "p1"), text if state
      assert_nil Rag::AnswerContract.part_state(reloaded, "p1"), text if state.nil?
      assert_equal text, Rag::AnswerContract.reply_slice(reloaded.replies.last, text) if state
    end
  end

  test "valid replies and observations survive unrelated invalid fields and keep multiple offsets" do
    message = "AX1 abrió. Se oyó un chasquido. AX1 cerró."
    episode = open_episode("¿Cómo quedó AX1 al empezar y al terminar?")
    spans = Rag::TurnSpans.new(message)
    validated = validate(numbered(
      replies: [
        { "part_id" => "p1", "state" => "complete", "spans" => [ 0, 2 ], "missing" => [] },
        { "part_id" => "p9", "state" => "complete", "spans" => [ 4 ], "missing" => [] }
      ],
      symptom: { "status" => "cleared_in_test", "symptom_span" => 0, "test_span" => 0 },
      observations: [ 1, spans.to_prompt.size ],
      search: [ "chasquido", 34 ]
    ), spans, episode, message)
    assert_equal %w[unknown_part invalid_shape distinct_technician_spans_required invalid_technician_span], validated.errors.pluck("reason")
    assert_equal [ "Se oyó un chasquido.", "AX1 abrió.", "AX1 cerró." ], validated.payload.fetch("observations")
    assert_equal "undetermined", validated.diagnosis.status
    assert_nil validated.diagnosis.test
    assert_equal "chasquido", validated.diagnosis.search
    store(episode, message, validated)
    reloaded = Rag::ActiveEpisode.parse(episode.to_h)
    assert_equal "AX1 abrió. … AX1 cerró.", Rag::AnswerContract.reply_slice(reloaded.replies.sole, message)
  end

  test "a correlated photo can answer a check but cannot establish unknown or the symptom" do
    message = "Adjunto la placa."
    episode = open_episode("¿Qué rótulo se distingue al lado del indicador?")
    photo = Rag::ActivePhotoContext.new(status: "loaded", field_photo_id: 1, correlation_id: "photo:trial",
      projection: { "summary" => "El indicador dice AX1.", "relevance_to_goal" => "relevant" })
    spans = Rag::TurnSpans.new(message, photo_context: photo)
    visual = spans.to_prompt.find { |span| span["source"] == "photo" }.fetch("index")
    row = { "part_id" => "p1", "state" => "unknown", "spans" => [ visual ], "missing" => [] }
    invalid = validate(numbered(replies: [ row ],
      symptom: { "status" => "persists", "symptom_span" => visual, "test_span" => -1 }), spans, episode, message)
    assert_empty invalid.replies
    assert_includes invalid.errors.pluck("reason"), "invalid_photo_state"
    assert_includes invalid.errors.pluck("reason"), "invalid_technician_span"
    assert_equal "undetermined", invalid.diagnosis.status

    valid = validate(numbered(replies: [ row.merge("state" => "complete") ]), spans, episode, message)
    assert_empty valid.errors
    store(episode, message, valid, photo: photo)
    reloaded = Rag::ActiveEpisode.parse(episode.to_h)
    reply = reloaded.replies.sole
    assert_equal [ "photo", "photo:trial" ], reply.values_at("src", "cid")
    assert_equal "El indicador dice AX1.", Rag::AnswerContract.reply_slice(reply, photo.reply_text)
  end

  test "a rewritten code is dropped and the technician's sentence is kept" do
    message = "En el historial figura BX28."
    parsed = validate(numbered(identities: [ fault_identity("BX27").merge("fault_evidence_span" => 0) ]),
      Rag::TurnSpans.new(message), Rag::ActiveEpisode.new, message)

    assert_empty parsed.payload.fetch("assertions")
    assert_equal [ "En el historial figura BX28" ], parsed.payload.fetch("observations")
    assert_equal [ "not_literal" ], parsed.field_drops.pluck("reason")
  end

  test "a spaced dotted code stays one fragment and is not rewritten" do
    message = "Figura A32 . 4 en el registro."
    spans = Rag::TurnSpans.new(message)

    assert_equal [ "Figura A32 . 4 en el registro." ], spans.sentences.map(&:text)
    parsed = validate(numbered(identities: [ fault_identity("A32.4").merge("fault_evidence_span" => 0) ]),
      spans, Rag::ActiveEpisode.new, message)

    assert_empty parsed.payload.fetch("assertions")
    assert parsed.payload.fetch("observations").any? { |text| text.include?("A32 . 4") }
  end

  test "a code reported in a statement is the fault and a question or a hedge is not" do
    reported = "AX1 sigue apagdo y ahora figura CF-05."
    spans = Rag::TurnSpans.new(reported)
    parsed = validate(numbered(
      identities: [ { "span" => "CF-05", "act" => "mention", "slot_hint" => "fault_code" } ],
      observations: [ 0 ]
    ), spans, Rag::ActiveEpisode.new, reported)

    assert_equal [ "assert", "fault_code" ], parsed.payload.fetch("assertions").sole.values_at("act", "slot_hint")
    assert_equal [ "CF-05" ], parsed.grounded_faults

    question = "¿Qué significa CF-05?"
    asked = validate(numbered(identities: [ { "span" => "CF-05", "act" => "mention", "slot_hint" => "fault_code" } ]),
      Rag::TurnSpans.new(question), Rag::ActiveEpisode.new, question)
    assert_equal "mention", asked.payload.fetch("assertions").sole.fetch("act")
    assert_empty asked.grounded_faults

    hedge = "Creo que puede ser CF-05."
    hedged = validate(numbered(identities: [ { "span" => "CF-05", "act" => "mention", "slot_hint" => "fault_code" } ]),
      Rag::TurnSpans.new(hedge), Rag::ActiveEpisode.new, hedge)
    assert_equal "mention", hedged.payload.fetch("assertions").sole.fetch("act")
    assert_empty hedged.grounded_faults
  end

  test "a mixed report keeps an omitted statement and an empty list stays empty" do
    message = "Un segundo. No pude leer el manual. AX1 sigue apagdo."
    spans = Rag::TurnSpans.new(message)
    selected = spans.to_prompt.find { |row| row.fetch("text").include?("apagdo") }.fetch("index")
    episode = open_episode("¿Qué indicaba AX1?")
    parsed = validate(numbered(observations: [ selected ]), spans, episode, message)

    assert_includes parsed.payload.fetch("observations"), "No pude leer el manual."
    assert parsed.payload.fetch("observations").none? { |text| text == "Un segundo" }

    empty = validate(numbered(observations: []), spans, episode, message)
    assert_empty empty.payload.fetch("observations")
  end

  test "a blocked reply that names another source without a value is unknown" do
    message = "No tengo el diagrama previo de esta instalación. Sí puedo leer la etiqueta original del cable."
    episode = open_episode("¿Qué borne figuraba asignado al cable en el diagrama previo de esta instalación?")
    spans = Rag::TurnSpans.new(message)
    reply = { "part_id" => "p1", "state" => "partial", "spans" => [ 0, 1 ], "missing" => [],
              "next_question" => "¿Qué borne indica la etiqueta original del cable?", "blocks_intervention" => true }
    parsed = validate(numbered(move: "answer_pending", replies: [ reply ], observations: [ 1 ]), spans, episode, message)

    assert_equal "unknown", parsed.replies.sole.fetch("state")
    assert_equal "No tengo el diagrama previo de esta instalación.", parsed.replies.sole.fetch("quote")

    measured = "Medí 0 V en el borne. No tengo el plano anterior."
    measured_spans = Rag::TurnSpans.new(measured)
    kept = validate(numbered(move: "answer_pending", replies: [ reply.merge("spans" => [ 0 ]) ], observations: [ 0 ]),
      measured_spans, episode, measured)
    assert_equal "partial", kept.replies.sole.fetch("state")
  end

  test "published reasons survive reload and appear in open checks" do
    why = "Separar el indicador principal del auxiliar"
    field = Rag::FollowupQuestion.extract(%(<seguimiento accion="nueva" origen="terreno" motivo_pregunta="#{why}">¿Qué rótulo se distingue?</seguimiento>))
    episode = Rag::ActiveEpisode.open(correlation_id: "query:initial", now: Time.current)
    decision = Rag::NextStep.new(episode:, outcome: nil, diagnosis: nil, sources: [], technician_texts: [],
      photo_context: nil, correlation_id: "query:initial", locale: :es).call(field)
    assert_equal :new, decision.action
    assert_nil Rag::ActiveEpisodeTurn.apply_next_step!(episode, decision, "query:initial")

    reloaded = Rag::ActiveEpisode.parse(episode.to_h)
    assert_equal why, Rag::AnswerContract.open_checks(reloaded).sole.fetch("why")
  end

  private

  def fault_identity(span)
    { "span" => span, "act" => "assert", "slot_hint" => "fault_code" }
  end

  test "a trial that states its own result is grounded by the completed intervention reported apart" do
    message = "Cambié el contacto de la cerradura del piso 5 y hice 10 viajes sin fallas."
    spans = Rag::TurnSpans.new(message)
    rows = spans.to_prompt
    change = rows.find { |row| row["text"].start_with?("Cambié") && row["text"].exclude?("viajes") }.fetch("index")
    trial = rows.find { |row| row["text"].start_with?("hice 10 viajes") }.fetch("index")
    symptom = { "status" => "cleared_in_test", "symptom_span" => trial, "test_span" => trial, "outcomes" => [ trial ], "trial_complete" => true }
    episode = open_episode("¿Cambió el contacto de la cerradura del piso 5?")

    grounded = validate(numbered(symptom: symptom, observations: [ change ],
      checks: [ { "span" => change, "status" => "done", "result_span" => trial } ]), spans, episode, message)
    assert_empty grounded.errors
    assert_equal "cleared_in_test", grounded.diagnosis.status
    assert grounded.diagnosis.trial_complete?
    assert_equal [ spans[trial].text ], grounded.diagnosis.trial_outcomes

    alone = validate(numbered(symptom: symptom, observations: [ change ]), spans, episode, message)
    assert_equal %w[distinct_technician_spans_required], alone.errors.pluck("reason")
    assert_equal "undetermined", alone.diagnosis.status
  end

  test "a verification beside a trial the interpreter declares complete is dropped and traced" do
    message = "Cambié el contacto de la cerradura del piso 5 y hice 10 viajes sin fallas."
    spans = Rag::TurnSpans.new(message)
    rows = spans.to_prompt
    change = rows.find { |row| row["text"].start_with?("Cambié") && row["text"].exclude?("viajes") }.fetch("index")
    trial = rows.find { |row| row["text"].start_with?("hice 10 viajes") }.fetch("index")
    symptom = { "status" => "cleared_in_test", "symptom_span" => trial, "test_span" => trial, "outcomes" => [ trial ],
                "verification" => { "span" => trial, "question" => "¿Los 10 viajes pasaron por el piso 5?" } }
    episode = open_episode("¿Cambió el contacto de la cerradura del piso 5?")
    checks = [ { "span" => change, "status" => "done", "result_span" => trial } ]

    complete = validate(numbered(symptom: symptom.merge("trial_complete" => true), checks: checks), spans, episode, message)
    assert_nil complete.diagnosis.verification_question
    assert complete.diagnosis.trial_complete?
    assert_includes complete.field_drops, { "field" => "symptom.verification", "reason" => "verification_on_complete_trial" }

    held = validate(numbered(symptom: symptom.merge("test_span" => change, "trial_complete" => false), checks: checks), spans, episode, message)
    assert_equal "¿Los 10 viajes pasaron por el piso 5?", held.diagnosis.verification_question
  end

  def open_episode(question)
    episode = Rag::ActiveEpisode.open(correlation_id: "query:initial", now: Time.current)
    episode.pending_question = { "type" => "documented_context", "question" => question, "targets" => [], "purpose" => "diagnostic" }
    Rag::AnswerContract.stamp!(episode)
    episode
  end

  def numbered(**changes)
    { move: "report", identities: [], observations: [], clarification_target: nil, new_work_evidence: -1, checks: [], replies: [],
      symptom: { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 }, search: [] }.merge(changes).stringify_keys
  end

  def validate(payload, spans, episode, text)
    Rag::NumberedPerception.new(payload, spans: spans, episode: episode, turn: text)
  end

  def store(episode, text, validated, photo: nil)
    report = Rag::AnswerContract.apply!(episode, turn: text, correlation_id: photo&.correlation_id || "query:trial",
      proposals: validated.replies, contract: true, field: "present", photo_context: photo)
    assert_empty report.fetch("refused")
  end
end
