# frozen_string_literal: true

require "test_helper"

class Rag::CompanionOfferPromptTest < ActiveSupport::TestCase
  test "the opening contextual user message offers only a new question" do
    prompt = prepare
    assert_includes prompt.user, '<seguimiento accion="nueva"'
    assert_not_includes prompt.user, "aplaza="
    assert_not_includes prompt.user, 'accion="repetir"'
    assert_includes prompt.user, "si no corresponde ninguna, no escribas la etiqueta"
    assert_includes prompt.user, "Escribe el marco antes del seguimiento."
    assert_includes prompt.user, "incluye una línea cand o fijar"
    assert_not_includes prompt.user, "déjalo vacío"
    assert_not_includes prompt.user, "o ninguno"
  end

  test "a diagnostic check offers repeat and a new question with the actual reference" do
    prompt = prepare(purpose: "diagnostic")
    assert_includes prompt.user, '<seguimiento accion="repetir"'
    assert_match(/<seguimiento accion="nueva"[^>]*aplaza="q1.p1"/, prompt.user)
  end

  test "an open diagnostic check says that omitting the tag repeats the question" do
    assert_includes prepare(purpose: "diagnostic").user, Rag::CompanionDirectAnswer::OPEN_CHECK_NOTE
    assert_not_includes prepare(purpose: "safety").user, Rag::CompanionDirectAnswer::OPEN_CHECK_NOTE
    assert_not_includes prepare.user, Rag::CompanionDirectAnswer::OPEN_CHECK_NOTE
  end

  test "a safety check only offers repeat" do
    prompt = prepare(purpose: "safety")
    assert_includes prompt.user, '<seguimiento accion="repetir"'
    assert_not_includes prompt.user, 'accion="nueva"'
    assert_not_includes prompt.user, "aplaza="
  end

  test "the contextual system message carries no all-purpose template" do
    prompt = prepare
    assert_not_includes prompt.system, 'aplaza="qN.pN"'
    assert_not_includes prompt.system, "<seguimiento "
  end

  test "a serialized episode with an open diagnostic part offers the real deferral" do
    prompt = prepare(purpose: "diagnostic", serialized: true)
    assert_match(/aplaza="q1.p1"/, prompt.user)
    assert_equal %w[repetir nueva], offered_actions(prompt.user)
  end

  test "a serialized episode offers closure when the test cleared and only a diagnostic part stays open" do
    prompt = prepare(purpose: "diagnostic", serialized: true, diagnosis: cleared)
    text = "#{prompt.system}\n#{prompt.user}"
    assert_includes offered_actions(prompt.user), "cerrar"
    assert_includes text, 'accion="cerrar"'
    assert_includes text, "Si el técnico confirma el funcionamiento"
    assert_match(/aplaza="q1.p1"/, prompt.user)
  end

  test "a cleared serialized episode with nothing open offers a new question and closure" do
    prompt = prepare(serialized: true, diagnosis: cleared)
    text = "#{prompt.system}\n#{prompt.user}"
    assert_equal %w[nueva cerrar], offered_actions(prompt.user)
    assert_includes text, 'accion="cerrar"'
    assert_includes text, "Si el técnico confirma el funcionamiento"
    assert_includes text, Rag::CompanionDirectAnswer::LIKELY_RESULT
  end

  test "closure guidance connects the reported observation and symptom to the verification in that test" do
    report = "El eje completó el recorrido. El indicador se mantuvo encendido al terminar. El ruido no volvió durante la prueba."
    diagnosis = Rag::DiagnosticTurn.parse(
      { "status" => "cleared_in_test", "symptom" => "El ruido no volvió durante la prueba", "test" => "El eje completó el recorrido" },
      turn: report
    )
    guidance = "explica cómo la observación reportada, su condición y el estado del síntoma respaldan el resultado"
    prompt = prepare(diagnosis: diagnosis, report: report)

    assert_includes prompt.user, report
    assert_includes prompt.user, '<seguimiento accion="cerrar"></seguimiento>'
    assert_includes prompt.user, guidance
    assert_includes prompt.user, "el criterio de la fuente aplicable"
    assert_includes prompt.user, "Separa lo que quedó sin verificar"
    assert_includes prompt.user, "sin volver a pedir lo ya informado"
    assert_not_includes prepare(report: report).user, guidance
    assert_not_includes prepare(purpose: "safety", diagnosis: diagnosis, report: report).user, guidance

    legacy = prepare(diagnosis: diagnosis, report: report, flag: "false")
    assert_includes legacy.user, guidance
    assert_not_includes legacy.system, guidance
  end

  test "the prompt offers the same actions NextStep validates for that serialized turn" do
    episode = open_episode(purpose: "diagnostic")
    diagnosis = cleared
    session = FieldCases::TurnContext.new(active_episode: episode.to_h, conversation_history: [])
    session.send(:remember_diagnostic_turn, "query:trial", diagnosis)
    prompt = Rag::CompanionDirectAnswer.prepare(raw_question: "AX1 vibró.", chunks: [], episode: episode.to_h,
      session: session, correlation_id: "query:trial")
    outcome = Rag::CheckOutcome.current(episode: episode.to_h, session: session, correlation_id: "query:trial")
    finish, parsed = [
      Rag::NextStep.offer(episode: episode.to_h, outcome: outcome, diagnosis: diagnosis),
      Rag::NextStep.offer(episode: Rag::ActiveEpisode.parse(episode.to_h), outcome: outcome, diagnosis: diagnosis)
    ]

    assert_equal parsed.fetch(:actions), offered_actions(prompt.user)
    assert_equal parsed.fetch(:actions), finish.fetch(:actions)
    assert_equal "q1.p1", finish[:defer]
  end

  test "an indexed observation puts evidencia on the terrain form and not on the manual form" do
    episode = open_episode(purpose: "diagnostic")
    episode.append_observation!("AX1 vibró", correlation_id: "query:trial")
    session = FieldCases::TurnContext.new(active_episode: episode.to_h, conversation_history: [])
    prompt = Rag::CompanionDirectAnswer.prepare(raw_question: "AX1 vibró.", chunks: [], episode: episode,
      session: session, correlation_id: "query:trial")

    assert_includes prompt.user, "1. AX1 vibró"
    assert_includes prompt.user, 'origen="terreno" evidencia="k"'
    assert_includes prompt.user, 'origen="manual" fuente="n"'
    assert_not_includes prompt.user, 'fuente="n" evidencia='
    assert_includes prompt.user, "Pide una sola observación en ese alcance"
    assert_includes prompt.user, "Un piso del historial ubica el registro del evento"
  end

  test "a deferral without an indexed observation keeps the terrain form without evidencia" do
    prompt = prepare(purpose: "diagnostic")
    terrain = prompt.user[/<seguimiento[^>]*origen="terreno"[^>]*>/]
    assert_includes terrain, 'origen="terreno"'
    assert_not_includes terrain, "evidencia="
  end

  test "the contextual guide asks for the result after an uncorrected condition" do
    contextual = Rag::CompanionDirectAnswer.system_prompt(contextual: true)
    result = "después de esa corrección, sin describir el procedimiento"
    indexed = "Cuando la rama del manual es una acción (revisar, comprobar, medir), pide al técnico que la haga y dile qué debe informarte."
    assert_includes contextual, result
    assert_includes contextual, indexed
    assert_includes contextual, "pregunta también si se registró un evento nuevo de ese código"
    assert_includes contextual, "Conduce el diagnóstico aunque el técnico solo informe un hallazgo"
    assert_includes contextual, "Cuando ya consten las condiciones de una acción aplicable, recomienda la acción por iniciativa propia"
    assert_includes contextual, "la restricción que conserva"
    assert_not_includes contextual, "Si hay ramas abiertas, la pregunta es una de ellas"
    assert_not_includes contextual, "No repitas una pregunta por inercia."
    assert_includes contextual, "Di qué indica el código y adónde orienta el síntoma."
    assert_not_includes contextual, "Si abre varias causas documentadas, pide comprobar una."
    assert_not_includes Rag::CompanionDirectAnswer::BASE_PROMPT, result
    assert_not_includes Rag::CompanionDirectAnswer.system_prompt, result
    assert_not_includes Rag::CompanionDirectAnswer.system_prompt, indexed
  end

  test "a pending diagnostic check can yield to a more useful supported observation" do
    prompt = prepare(purpose: "diagnostic", report: "Todavía no verifiqué ese estado. Adjunto una foto.")
    assert_equal %w[repetir nueva], offered_actions(prompt.user)
    assert_includes prompt.user, 'aplaza="q1.p1"'

    guidance = "Si la oferta permite aplazarla y la evidencia respalda una pregunta más útil"
    assert_includes prompt.system, guidance
    assert_includes prompt.system, "usa «nueva» con el motivo y el respaldo que exige la oferta"
    assert_includes prompt.system, "el dato que distingue las causas plausibles o cambia la acción"
    assert_includes prompt.system, "Trata el vínculo de la foto con el síntoma como hipótesis"

    assert_not_includes Rag::CompanionDirectAnswer.system_prompt, guidance
    legacy = prepare(purpose: "diagnostic", flag: "false")
    assert_includes legacy.system, guidance
    assert_not_includes legacy.user, guidance
  end

  test "the contextual guide keeps a technician reading apart from the manual value" do
    contextual = Rag::CompanionDirectAnswer.system_prompt(contextual: true)
    sentence = "La lectura que reporta el técnico va en su propia oración, atribuida a él y sin [n]"
    assert_includes contextual, sentence
    assert_not_includes Rag::CompanionDirectAnswer::BASE_PROMPT, sentence
    assert_not_includes Rag::CompanionDirectAnswer.system_prompt, sentence
  end

  test "FIELD_CHECK_OUTCOME=false does not restore the recorded system prompt" do
    text = Rag::CompanionDirectAnswer.system_prompt
    assert_includes text, Rag::CompanionDirectAnswer::FOLLOWUP_CONTRACT
    assert_not_equal Rag::CompanionDirectAnswer::SYSTEM_PROMPT, text
    assert_equal "7313965b57032993c7c8bd2a89de1faa4754fde3d20c8b27f36ddc043fd5c9e5",
      Digest::SHA256.hexdigest(Rag::CompanionDirectAnswer::SYSTEM_PROMPT)
  end

  test "loading the system prompt requires the closure anchor" do
    error = assert_raises(ArgumentError) do
      Rag::CompanionDirectAnswer.send(:insert_closure_prompt, "Prompt without the closure anchor")
    end
    assert_match(/Missing closure anchor/, error.message)
  end

  private

  def prepare(purpose: nil, serialized: false, diagnosis: nil, report: "AX1 vibró.", flag: "true")
    episode = open_episode(purpose: purpose)
    session = FieldCases::TurnContext.new(active_episode: episode.to_h, conversation_history: [])
    session.send(:remember_diagnostic_turn, "query:trial", diagnosis) if diagnosis
    Rag::CompanionDirectAnswer.prepare(raw_question: report, chunks: [], episode: (serialized ? episode.to_h : episode),
      session: session, correlation_id: "query:trial")
  end

  def open_episode(purpose: nil)
    episode = Rag::ActiveEpisode.open(correlation_id: "query:initial", now: Time.current)
    if purpose
      episode.pending_question = { "type" => "documented_context", "question" => "¿Qué estado muestra AX1?",
        "targets" => [], "purpose" => purpose, "asked_cid" => "query:initial" }
      Rag::AnswerContract.stamp!(episode)
    end
    episode
  end

  def cleared
    Rag::DiagnosticTurn.new("cleared_in_test", "AX1 se detuvo.", "AX1 volvió a andar.", nil, nil, indexed: true)
  end

  def offered_actions(text)
    text.scan(/accion="(repetir|nueva|cerrar)"/).flatten.uniq
  end
end
