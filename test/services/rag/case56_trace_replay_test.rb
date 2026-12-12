# frozen_string_literal: true

require "test_helper"
require_relative "../../support/case_capture_replay"

class Rag::Case56TraceReplayTest < ActiveSupport::TestCase
  include CaseCaptureReplay

  TURNS = CaseCaptureReplay.load_capture("otis_case56_20261203.json").fetch("turns")

  class Interpreter
    attr_reader :requests

    def initialize(responses)
      @responses = responses
      @requests = []
    end

    def converse(params)
      @requests << JSON.parse(params.dig(:messages, 0, :content, 0, :text))
      raw = @responses.fetch(@requests.length - 1)
      block = { "tool_use" => { "name" => "turn_perception", "input" => raw } }
      message = Struct.new(:content).new([ block ])
      Struct.new(:output, :usage, :stop_reason).new(Struct.new(:message).new(message), {}, "tool_use")
    end
  end

  test "the captured second turn stores the code but repeats the broad inspection" do
    result, perception, = replay(2)
    turn = TURNS.fetch(1)

    assert_equal "partial", perception.part_replies.first.fetch("state")
    assert_nil result.apply_error
    assert_equal "S03", result.stored.fact("fault_code").fetch("value")
    assert_equal "partial", Rag::AnswerContract.part_state(result.stored, "p1")
    assert_equal :repeat, result.next_step.action
    assert_equal turn.fetch("followup").fetch("reason"), result.next_step.reason
    assert_equal turn.fetch("published"), result.answer
    assert_equal turn.fetch("spoken"), result.spoken
  end

  test "the captured fourth turn stores post-intervention checks but repeats a pre-intervention question" do
    result, perception, client = replay(4)
    turn = TURNS.fetch(3)

    assert_equal 2, client.requests.size
    assert perception.pending_reply_unbound
    assert_equal "undetermined", perception.diagnosis.status
    assert_equal "pending_overflow", result.apply_error
    assert_includes result.stored.observations.pluck("text"), "El SDI se mantuvo estable en ambos viajes."
    assert_includes result.stored.checks.pluck("result"), "no apareció ningún S03 nuevo."
    assert_equal :repeat, result.next_step.action
    assert_equal turn.fetch("followup").fetch("reason"), result.next_step.reason
    assert_equal turn.fetch("published"), result.answer
    assert_equal turn.fetch("spoken"), result.spoken
  end

  test "the new code narrows the partial inspection to the next field datum even with the captured rejected draft" do
    raw = TURNS.fetch(1).fetch("interpreter_raw").deep_dup
    question = "¿A qué conector llega cada canal del encoder de rescate?"
    raw.fetch("replies").first.merge!("missing" => [ "Asignación actual de los canales" ], "next_question" => question)
    result, = replay(2, responses: [ raw ])

    assert_nil result.apply_error
    assert_equal "S03", result.stored.fact("fault_code").fetch("value")
    assert_includes result.stored.checks.pluck("result"), "Ambos conductores tienen continuidad"
    assert_equal "partial", Rag::AnswerContract.part_state(result.stored, "p1")
    assert_equal "p1", result.stored.pending_question.fetch("parts").first.fetch("id")
    assert_question(question, result)
  end

  test "a symptom cleared in the trial leaves only the remaining primary verification open" do
    turn = TURNS.fetch(3)
    message = turn.fetch("message")
    symptom = span(message, "El SDI se mantuvo estable en ambos viajes.")
    question = "¿En esos dos viajes, la dirección leída coincidió con la ordenada?"
    repair = turn.fetch("repair_raw").deep_dup
    repair["replies"] = [ retirement(message, trial: "Hice un viaje controlado en su vía y otro en bajada.", question: question) ]
    repair["checks"] << done_check(symptom)
    repair["symptom"] = { "status" => "cleared_in_test", "symptom_span" => symptom, "test_span" => 1 }

    result, perception, client = replay(4, responses: [ turn.fetch("interpreter_raw"), repair ])

    assert_equal 2, client.requests.size
    assert_not perception.pending_reply_unbound
    assert_equal "cleared_in_test", perception.diagnosis.status
    assert_nil result.apply_error
    assert_equal "obsolete", Rag::AnswerContract.part_state(result.stored, "p1")
    assert_equal "p2", result.stored.pending_question.fetch("parts").first.fetch("id")
    assert_includes result.stored.checks.pluck("result"), "El SDI se mantuvo estable en ambos viajes."
    assert_includes result.stored.checks.pluck("result"), "no apareció ningún S03 nuevo."
    assert_question(question, result)

    confirmation = TURNS.fetch(4).fetch("interpreter_raw").deep_dup
    confirmation["replies"] = [ { "part_id" => "p2", "state" => "complete", "spans" => [ 0 ], "missing" => [] } ]
    closed, = replay(5, responses: [ confirmation ], from: result.stored.to_h)
    assert_closed(closed)
  end

  test "the demo's unified last message closes with verification scoped to the reported trips" do
    message = "Restituí A a P7.4 y B a P7.5 y mantuve SDI-DIR en cero. Hice dos viajes controlados, uno en subida y otro en bajada. " \
      "En ambos, la dirección leída coincidió con la ordenada y el indicador SDI dejó de parpadear. " \
      "Al terminar, el LED 3 de DOWN estaba apagado y no apareció ningún S03 nuevo en el registro."
    trial = "Hice dos viajes controlados, uno en subida y otro en bajada."
    symptom = "el indicador SDI dejó de parpadear."
    readings = [ "la dirección leída coincidió con la ordenada", symptom,
      "el LED 3 de DOWN estaba apagado", "no apareció ningún S03 nuevo en el registro." ]
    raw = TURNS.fetch(3).fetch("interpreter_raw").merge(
      "observations" => [ 0, 1, 2, 3 ],
      "checks" => readings.map { |reading| done_check(span(message, reading)) },
      "replies" => [ retirement(message, trial: trial) ],
      "symptom" => { "status" => "cleared_in_test", "symptom_span" => span(message, symptom), "test_span" => span(message, trial) }
    )
    draft = <<~TEXT
      **Cierre: prueba de cableado de canales A y B**

      Según el manual, la corrección es "intercambiar entre sí los cables, en el conector P7.4 por el P7.5 de la SPBC_III" [6].

      **Resultado:** Informas que en los dos viajes controlados la dirección leída coincidió con la ordenada y el indicador SDI dejó de parpadear. Al terminar, el LED 3 de DOWN estaba apagado y no apareció ningún S03 nuevo en el registro.

      La verificación abarca las maniobras que reportaste.

      <seguimiento accion="cerrar"></seguimiento>
    TEXT
    result, perception, = replay(4, responses: [ raw ], message: message, draft: draft)

    assert_equal "cleared_in_test", perception.diagnosis.status
    assert_equal "obsolete", Rag::AnswerContract.part_state(result.stored, "p1")
    readings.each { |reading| assert_includes result.stored.checks.pluck("result"), reading }
    assert_closed(result)
    assert_not result.result[:companion_contract_invalid], result.result[:companion_publication].inspect
    [ result.answer, result.spoken ].each do |text|
      assert_includes text, "dos viajes controlados"
      assert_includes text, "no apareció ningún S03 nuevo"
    end
    # The closing draft is the case summary: its title and citation stay,
    # and the results it does not state in the technician's words follow it.
    assert result.answer.start_with?("**Cierre: prueba de cableado de canales A y B**"), result.answer
    assert_not_includes result.answer, "el técnico indicó"
    assert_includes result.answer, "Resultado informado: «Hice dos viajes controlados, uno en subida y otro en bajada»"
    assert_includes result.answer, "El diagnóstico queda cerrado para las condiciones de la prueba reportada."
  end

  private

  def assert_question(question, result)
    assert_equal :new, result.next_step.action
    assert_equal question, result.stored.pending_question.fetch("question")
    assert_equal question, Rag::PendingQuestion.question_in(result.answer, locale: :es)
    assert result.spoken.end_with?(question), result.spoken
    [ result.answer, result.spoken ].each { |text| assert_equal 1, text.count("?") }
  end

  def assert_closed(result)
    assert_nil result.apply_error
    assert_equal :close, result.next_step.action
    assert_nil result.stored.pending_question
    [ result.answer, result.spoken ].each do |text|
      assert_includes text, "dejó de parpadear"
      assert_not_includes text, "¿"
    end
  end

  def span(message, fragment)
    Rag::TurnSpans.new(message).to_prompt.find { |row| row.fetch("text") == fragment }.fetch("index")
  end

  def retirement(message, trial:, question: nil)
    { "part_id" => "p1", "state" => "obsolete", "spans" => [ 0, span(message, trial) ], "missing" => [],
      "reason" => "La intervención ya se hizo y se reportó la prueba posterior.", "next_question" => question }.compact
  end

  def done_check(index)
    { "span" => index, "status" => "done", "result_span" => index }
  end

  def replay(number, responses: nil, draft: nil, message: nil, from: nil)
    turn = TURNS.fetch(number - 1)
    history = TURNS.first(number - 1)
    message ||= turn.fetch("message")
    cid = turn.fetch("correlation_id")
    checkpoint = from || turn.fetch("episode_before")
    now = Time.iso8601(checkpoint.fetch("updated_at"))
    client = Interpreter.new(responses || turn.values_at("interpreter_raw", "repair_raw").compact)

    travel_to now do
      episode = episode_from(checkpoint)
      session = FieldCases::TurnContext.new(active_episode: episode.to_h, conversation_history: history_rows(history))
      perception = Rag::TurnInterpreter.call(turn: message, episode: episode, viewer_account: nil,
        correlation_id: cid, client: client, session: session).perception
      assert perception
      decision = Rag::RoutePolicy.call(previous: episode, perception: perception, focus_count: 2, turn: message)
      Rag::WorkContextReducer.apply!(episode: episode, perception: perception, decision: decision, turn: message,
        correlation_id: cid, now: now)
      session.send(:record_check_outcome!, episode, perception, cid)
      session.send(:remember_diagnostic_turn, cid, perception.diagnosis)
      result = publish_draft(draft || turn.fetch("draft"), turn: turn, message: message, episode: episode, session: session,
        manufacturer: "Otis", technician_texts: [ message, *history.pluck("message") ])
      step = result.fetch(:next_step)
      error = Rag::ActiveEpisodeTurn.apply_next_step!(episode, step, cid)
      session.active_episode = episode.to_h
      session.check_outcome = nil
      spoken = FieldCases::SpokenAnswer.call(result.fetch(:answer), session:, correlation_id: cid,
        locale: :es, repeated_question: (step.line if step.repeat?))
      stored = Rag::ActiveEpisode.parse(episode.to_h)
      [ Replay.new(result: result, apply_error: error, spoken: spoken, stored: stored), perception, client ]
    end
  end
end
