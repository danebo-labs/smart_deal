# frozen_string_literal: true

require "test_helper"
require_relative "../../support/field_case_history_helper"

class FieldCases::SpokenAnswerTest < ActiveSupport::TestCase
  include FieldCaseHistoryHelper

  OTIS = "test/fixtures/files/field_companion/otis_29_spoken_replay.json"
  PILOT = "test/fixtures/files/field_companion/pilot_2026_11_19.json"

  {
    3 => [ /guía inferior.*suciedad y residuos/i, /no puede confirmar.*DCL/i ],
    5 => [ /retirar los residuos.*cerró por completo.*0102 no volvió/i, /DCL y DFC quedan pendientes/i ],
    6 => [ /DFC se encendió.*0102 no reapareció/i, /DCL sigue sin verificar/i ]
  }.each do |number, facts|
    test "Otis 29 T#{number} speaks the published finding and verification state after reload" do
      rows = JSON.parse(Rails.root.join(OTIS).read)
      replay(rows, number, facts)
    end
  end

  test "28 T4 speaks the technician's observation and uncertainty after reload" do
    rows = JSON.parse(Rails.root.join(PILOT).read).dig("cases", "28", "turns")
    replay(rows, 4, [ /tronco no engancha.*desalineado/i, /no sé todavía si es la causa/i ])
  end

  test "speech strips publication formatting and reads only the linked final question" do
    kase = open_case
    admission = admit(kase, locale: "es")
    context = FieldCases::TurnContext.build(admission.field_case, focus: [])
    cid = admission.turn.correlation_id
    episode = Rag::ActiveEpisode.open(correlation_id: cid, now: Time.current)
    question = "¿Está cerrado? ¿Se mantiene cerrado?"
    episode.pending_question = Rag::PendingQuestion.from_publication(question).merge("asked_cid" => cid, "purpose" => "diagnostic")
    context.update!(active_episode: episode.to_h)
    answer = <<~TEXT
      Hallazgo: La hoja se detuvo en la guía [1, p. 42]. Un rodillo está flojo (páginas 9–10). Una tercera oración.

      **Comprobación:** #{question}
    TEXT

    expected = "La hoja se detuvo en la guía. Un rodillo está flojo. ¿Se mantiene cerrado?"
    assert_equal expected, FieldCases::SpokenAnswer.call(answer, session: context, correlation_id: cid, locale: :es)
    assert_equal expected.split(" ¿").first,
                 FieldCases::SpokenAnswer.call(answer, session: context, correlation_id: "query:unlinked", locale: :es)
  end

  test "a closing speaks both trips and the new-code check, with the source as subject" do
    kase = open_case
    admission = admit(kase, locale: "es")
    context = FieldCases::TurnContext.build(admission.field_case, focus: [])
    cid = admission.turn.correlation_id
    context.update!(active_episode: Rag::ActiveEpisode.open(correlation_id: cid, now: Time.current).to_h)
    finding = "Hallazgo: [1] documenta la causa de S03 en su fila."
    trips = "Hiciste un viaje en subida con la dirección correcta. Hiciste otro en bajada con la dirección correcta."
    result = "El indicador no parpadeó. No apareció un código nuevo en esas maniobras."
    outcomes = [
      "Resultado: #{trips} #{result}",
      "Resultado: #{trips}\n#{result}",
      "**Resultado**\n\n#{trips}\n#{result}",
      "### Resultado\n#{trips}\n#{result.sub('código nuevo', "código\nnuevo")}",
      "Resultado (usted): #{trips}\n#{result}",
      "**Resultado (técnico):**\n#{trips}\n#{result}"
    ]

    outcomes.each do |outcome|
      answer = "#{finding}\n\n#{outcome}\n\nIntervención: Restituiste los conductores."
      spoken = FieldCases::SpokenAnswer.call(answer, session: context, correlation_id: cid, locale: :es)

      assert_equal "La fuente documenta la causa de S03 en su fila. #{trips} #{result}", spoken, outcome
    end
  end

  test "a result section speaks a persistent Thyssen fault and a pending check without a finding heading" do
    kase = open_case
    admission = admit(kase, locale: "es")
    context = FieldCases::TurnContext.build(admission.field_case, focus: [])
    cid = admission.turn.correlation_id
    context.update!(active_episode: Rag::ActiveEpisode.open(correlation_id: cid, now: Time.current).to_h)
    answer = <<~TEXT
      Revisamos el cierre de la puerta en el Thyssen.
      Todavía se está evaluando la falla.

      **Resultado:**
      La puerta completó el cierre.
      El display sigue mostrando EA.
      Falta comprobar otro ciclo de apertura y cierre.

      ## Manual
      Este apartado describe el circuito de puertas.
    TEXT

    spoken = FieldCases::SpokenAnswer.call(answer, session: context, correlation_id: cid, locale: :es)

    assert_equal "La puerta completó el cierre. El display sigue mostrando EA. " \
                 "Falta comprobar otro ciclo de apertura y cierre.", spoken
  end

  test "speech prioritizes the published correction after the recorded cable positions" do
    kase = open_case
    admission = admit(kase, locale: "es")
    context = FieldCases::TurnContext.build(admission.field_case, focus: [])
    cid = admission.turn.correlation_id
    episode = Rag::ActiveEpisode.open(correlation_id: cid, now: Time.current)
    question = "¿Qué observó en el SDI durante la prueba?"
    episode.pending_question = Rag::PendingQuestion.from_publication(question).merge("asked_cid" => cid, "purpose" => "diagnostic")
    context.update!(active_episode: episode.to_h)
    answer = <<~TEXT
      Según su lectura, hoy A está en P7.5 y B en P7.4. En la última prueba correcta, A estaba en P7.4 y B en P7.5.

      Como usted quiere conservar SDI-DIR en 0, la corrección compatible es intercambiar los cables de P7.4 y P7.5 para volver al cableado registrado.

      #{question}
    TEXT

    spoken = FieldCases::SpokenAnswer.call(answer, session: context, correlation_id: cid, locale: :es)

    assert_equal "Como usted quiere conservar SDI-DIR en 0, la corrección compatible es intercambiar los cables de " \
                 "P7.4 y P7.5 para volver al cableado registrado. #{question}", spoken
  end

  test "speech keeps the condition on a qualified recommendation without reading the manual separately" do
    kase = open_case
    admission = admit(kase, locale: "en")
    context = FieldCases::TurnContext.build(admission.field_case, focus: [])
    cid = admission.turn.correlation_id
    context.update!(active_episode: Rag::ActiveEpisode.open(correlation_id: cid, now: Time.current).to_h)
    answer = <<~TEXT
      The Thyssen door still shows EA. The preliminary cycle was interrupted.

      **Recommended action (technician):**
      If the restraint is visibly misaligned, I recommend “checking the alignment against the recorded position” [2].
      Report whether the door closes after the check.

      Manual: The material also contains a separate procedure for the drive.
    TEXT

    spoken = FieldCases::SpokenAnswer.call(answer, session: context, correlation_id: cid, locale: :en)

    assert_equal "If the restraint is visibly misaligned, I recommend checking the alignment against the recorded position. " \
                 "Report whether the door closes after the check.", spoken
  end

  test "a repeated question is spoken without reading a stored passage sentence again" do
    spoken = speak_reading(repeated: true)

    assert_equal "La corrección todavía depende de esa lectura. ¿Qué lectura registraste antes del paro?", spoken
    assert_not_includes spoken, "rango nominal"
  end

  test "a new question leaves the stored passage sentence in the written answer" do
    spoken = speak_reading(repeated: false)

    assert_equal "La corrección todavía depende de esa lectura. ¿Qué lectura registraste antes del paro?", spoken
    assert_not_includes spoken, "rango nominal"
  end

  test "a recommendation is spoken even when its words are in the stored passage" do
    question = "¿Qué lectura registraste antes del paro?"
    action = "Revisar el conjunto antes de cerrar la prueba."
    spoken = speak_reading(repeated: false, question:, orientation: "Recomendación: #{action}",
      passage_sentence: "Si la lectura está en el rango nominal, la corrección documentada es revisar el conjunto.",
      passage: "La corrección documentada es revisar el conjunto antes de cerrar la prueba.")

    assert_includes spoken, action
    assert_includes spoken, question
  end

  test "a question speaks the sentence when the episode has no stored passage" do
    spoken = speak_reading(repeated: false, passage: "")

    assert_includes spoken, "Si la lectura está en el rango nominal, la corrección documentada es revisar el conjunto."
  end

  test "a repeated question still speaks the execution condition stored in the passage" do
    question = "¿Qué lectura registraste antes del paro?"
    condition = "Léelo en el equipo y sigue el procedimiento autorizado de la empresa."
    spoken = speak_reading(repeated: true, question:, orientation: nil, passage_sentence: condition, passage: "#{condition} El resto del apartado no cambia el paso.")

    assert_includes spoken, condition
    assert_includes spoken, question
  end

  # Field pilot 2026-12-11: the voice gives the manual's solutions and the
  # next question, nothing else; a quote ending in a period is read once.
  test "speech reads the quoted solutions of the manual and then the question" do
    kase = open_case
    admission = admit(kase, locale: "es")
    context = FieldCases::TurnContext.build(admission.field_case, focus: [])
    cid = admission.turn.correlation_id
    episode = Rag::ActiveEpisode.open(correlation_id: cid, now: Time.current)
    question = "¿Qué encontró al comprobar la señal de límite de apertura?"
    episode.pending_question = Rag::PendingQuestion.from_publication(question).merge("asked_cid" => cid, "purpose" => "diagnostic")
    context.update!(active_episode: episode.to_h)
    answer = <<~TEXT
      Err48 es el fallo de apertura de puerta.

      Las soluciones que recomienda el manual son:
      - «Compruebe si el CTB es normal.»
      - «Compruebe si la señal de límite de apertura de puerta es normal.»

      En la práctica, el controlador cuenta los intentos.

      #{question}
    TEXT

    assert_equal "Las soluciones que recomienda el manual son: Compruebe si el CTB es normal. " \
                 "Compruebe si la señal de límite de apertura de puerta es normal. #{question}",
                 FieldCases::SpokenAnswer.call(answer, session: context, correlation_id: cid, locale: :es)
  end

  test "speech keeps the safety condition that goes with the manual's solutions" do
    kase = open_case
    admission = admit(kase, locale: "es")
    context = FieldCases::TurnContext.build(admission.field_case, focus: [])
    cid = admission.turn.correlation_id
    episode = Rag::ActiveEpisode.open(correlation_id: cid, now: Time.current)
    question = "¿Qué encontró en el circuito de enclavamiento?"
    episode.pending_question = Rag::PendingQuestion.from_publication(question).merge("asked_cid" => cid, "purpose" => "diagnostic")
    context.update!(active_episode: episode.to_h)
    answer = <<~TEXT
      Las soluciones que recomienda el manual son:
      - «Verifique el circuito de enclavamiento de la puerta.»

      Revise el circuito según el procedimiento autorizado de la empresa.

      #{question}
    TEXT

    spoken = FieldCases::SpokenAnswer.call(answer, session: context, correlation_id: cid, locale: :es)
    assert_includes spoken, "Verifique el circuito de enclavamiento de la puerta."
    assert_includes spoken, "según el procedimiento autorizado de la empresa"
    assert spoken.end_with?(question)
  end

  private

  def speak_reading(repeated:, question: "¿Qué lectura registraste antes del paro?",
                    orientation: "La corrección todavía depende de esa lectura.",
                    passage_sentence: "Si la lectura está en el rango nominal, la corrección documentada es revisar el conjunto.",
                    passage: nil)
    kase = open_case
    admission = admit(kase, locale: "es")
    context = FieldCases::TurnContext.build(admission.field_case, focus: [])
    cid = admission.turn.correlation_id
    episode = Rag::ActiveEpisode.open(correlation_id: cid, now: Time.current)
    asked = repeated ? "query:previous" : cid
    episode.pending_question = Rag::PendingQuestion.from_publication(question).merge("asked_cid" => asked, "purpose" => "diagnostic")
    passage = "#{passage_sentence} Otro apartado describe el circuito." if passage.nil?
    context.update!(active_episode: episode.to_h)
    context.update!(case_evidence: { "sources" => [ { "n" => 1, "text" => passage } ] })
    body = [ orientation, passage_sentence, question ].compact.join("\n\n")
    FieldCases::SpokenAnswer.call(body, session: context, correlation_id: cid, locale: :es,
      repeated_question: (question if repeated))
  end

  def replay(rows, number, facts)
    kase = open_case
    rows.first(number - 1).each do |row|
      admission = admit_capture(kase, row)
      assert close_turn(kase, admission.turn, published_text: row.fetch("published")).ok?
    end
    row = rows.fetch(number - 1)
    admission = admit_capture(kase, row)
    context = FieldCases::TurnContext.build(admission.field_case, focus: [])
    episode = Rag::ActiveEpisode.open(correlation_id: admission.turn.correlation_id, now: Time.current)
    snapshot = episode.to_h.merge(row.fetch("observed_state")).merge("updated_at" => Time.current.iso8601)
    context.update!(active_episode: snapshot)
    answer = row.fetch("published")
    publisher = FieldCases::TextTurn.new(admission, account: kase.account, user: kase.user)
    closed = publisher.complete({ answer:, citations: [], provenance_segments: [] }, context, prompt_reply: answer)
    assert closed.ok?, closed.error.inspect
    saved = closed.turn.response.fetch("spoken")
    facts.each { |pattern| assert_match pattern, saved }
    assert_operator saved.count("?"), :<=, 1
    assert_no_match(/\[\d|\bpáginas?\b|\bp\.\s*\d|\bPregunta:/i, saved)
    assert_no_match(/\bDOS\b/, saved) if number == 3

    reopened = FieldCases::Read.fetch(account: kase.account, user: kase.user, field_case_id: kase.id)
    assert_equal saved, reopened.payload.fetch("turns").last.dig("response", "spoken")
    assert_equal saved, FieldCases::TextTurn.chat_response(closed.turn.reload).fetch("spoken")
    assert_equal answer, closed.turn.response.fetch("published_text")
  end

  def admit_capture(kase, row)
    cid = row.fetch("correlation_id")
    attributes = { message: row.fetch("message"), correlation_id: cid, locale: "es" }
    if cid.start_with?("photo:")
      attributes.merge!(kind: "photo", attachment_sha256: Digest::SHA256.hexdigest(cid))
    end
    admit(kase, **attributes).tap { |admission| assert admission.ok?, admission.error.inspect }
  end
end
