# frozen_string_literal: true

require "test_helper"

class Rag::Case46RecommendationReplayTest < ActiveSupport::TestCase
  CAPTURE = JSON.parse(Rails.root.join("test/fixtures/files/field_companion/otis_case46_20261202.json").read)
  VERIFICATION = "Si aplica la corrección, ¿cómo se comporta el SDI durante los viajes controlados y aparece un S03 nuevo en el registro?"
  RECOMMENDATION = "Restituya A a P7.4 y B a P7.5 y conserve SDI-DIR en 0."

  test "the captured recommendation survives without the negation of the removed alternative" do
    turn = CAPTURE.fetch("263")
    source = turn.fetch("source")
    sources = Array.new(source.fetch("number") - 1) { {} } + [ { "content" => source.fetch("row") } ]
    body = Rag::FollowupQuestion.extract(turn.fetch("draft")).body.sub(/<marco>.*?<\/marco>/m, "").strip
    backing = Rag::CompanionClaimBacking.call(text: body, sources: sources, technician_texts: [ turn.fetch("message") ])

    assert_includes backing.removed.pluck("reason"), "unbacked_citation"
    assert_includes backing.text, 'intercambiar entre sí los cables'
    assert_includes backing.text, "A en P7.4, B en P7.5"
    assert_not_includes backing.text, "Por eso no la recomiendo aquí"
    assert Rag::CompanionTurnPublication.call(text: backing.text, sources: sources).accepted?
  end

  test "the captured clarification routes to an answer with the verification still open" do
    turn = CAPTURE.fetch("264")
    episode = episode_before(turn)
    perception, decision = interpret(turn, episode)

    assert_equal "review_answer", perception.move
    assert decision.performs_retrieval?
    before = episode.pending_question.deep_dup
    replies = episode.replies.deep_dup

    Rag::WorkContextReducer.apply!(episode: episode, perception: perception, decision: decision,
      turn: turn.fetch("message"), correlation_id: turn.fetch("correlation_id"), now: Time.iso8601(episode.updated_at))

    assert_equal before, episode.pending_question
    assert_equal replies, episode.replies
    assert_equal [ "p3" ], Rag::AnswerContract.open_parts(episode).pluck("id")
  end

  test "the captured voice source gives the recommendation and current check without the older deferral" do
    turn = CAPTURE.fetch("263")
    episode = episode_before(CAPTURE.fetch("264"))
    session = context(episode, turn)
    assert_equal [ "r2" ], session.check_outcome.deferred.pluck("id")
    spoken = travel_to(Time.iso8601(episode.updated_at)) do
      FieldCases::SpokenAnswer.call(turn.fetch("published_text"), session: session,
        correlation_id: turn.fetch("correlation_id"), locale: :es)
    end

    assert_includes spoken, "La corrección que encaja con su objetivo es intercambiar los cables"
    assert_includes spoken, "¿el SDI sigue parpadeando"
    assert_not_includes spoken, "no la recomiendo"
    assert_not_includes spoken, "Danebo aplazó"
  end

  test "the question-only capture does not give an older deferral a second life in speech" do
    turn = CAPTURE.fetch("264")
    episode = episode_before(turn)
    episode.pending_question = turn.fetch("checkpoint")
    session = context(episode, turn)
    assert_equal [ "r2" ], session.check_outcome.deferred.pluck("id")

    spoken = travel_to(Time.iso8601(episode.updated_at)) do
      FieldCases::SpokenAnswer.call(turn.fetch("published_text"), session: session,
        correlation_id: turn.fetch("correlation_id"), locale: :es)
    end

    assert_equal turn.fetch("published_text"), spoken
  end

  test "a Fermator review can proceed but a vague reference and a safety check still ask first" do
    episode = Rag::ActiveEpisode.open(correlation_id: "query:fermator", now: Time.current, contract: Rag::AnswerContract::VERSION)
    episode.write_fact!("manufacturer", status: "known", value: "Fermator", source: "user",
      correlation_id: "query:fermator", at: Time.current.iso8601)
    question = "¿Cómo respondió la puerta en la prueba de reapertura?"
    episode.pending_question = Rag::PendingQuestion.from_publication(question).merge("purpose" => "diagnostic")
    Rag::AnswerContract.stamp!(episode)
    attributes = CAPTURE.fetch("264").fetch("interpreter_raw").merge("search" => [ "Fermator VF5 fuerza de reapertura" ])

    review = { "message" => "¿Puede explicar la recomendación anterior?", "interpreter_raw" => attributes }
    perception, decision = interpret(review, episode)
    assert_equal "review_answer", perception.move
    assert decision.performs_retrieval?

    vague = review.merge("message" => "¿Y con lo otro?")
    perception, decision = interpret(vague, episode)
    assert_equal "unclear", perception.move
    assert_equal "clarify_first", decision.decision
    assert_equal question, decision.clarification

    episode.pending_question["purpose"] = "safety"
    explicit = review.merge("interpreter_raw" => attributes.merge("move" => "review_answer", "clarification_target" => nil))
    perception, decision = interpret(explicit, episode)
    assert_equal "unclear", perception.move
    assert_equal "clarify_first", decision.decision
    assert_equal question, decision.clarification
    assert_equal "safety", decision.pending_question.fetch("purpose")
  end

  test "the captured field reply closes the terminal identification and publishes a cited correction and verification" do
    turn = CAPTURE.fetch("263")
    episode = episode_before(turn)
    perception, decision = interpret(turn, episode)
    reduce(episode, turn, perception, decision)
    assert_equal "complete", Rag::AnswerContract.part_state(episode, "p2")

    draft = <<~TEXT
      #{recommendation_draft}

      <seguimiento accion="nueva" finalidad="diagnostico" motivo_pregunta="Verificar la corrección en funcionamiento." origen="terreno">#{VERIFICATION}</seguimiento>
    TEXT
    session = context(episode, turn, perception)
    result = publish(draft, episode, turn, session)
    assert_recommendation(result)
    assert_includes result.fetch(:answer), VERIFICATION
    assert_equal :new, result.fetch(:next_step).action

    assert_nil Rag::ActiveEpisodeTurn.apply_next_step!(episode, result.fetch(:next_step), turn.fetch("correlation_id"))
    assert_equal VERIFICATION, episode.pending_question.fetch("question")
    assert_equal [ "p3" ], Rag::AnswerContract.open_parts(episode).pluck("id")
    assert_spoken(result, episode, turn, session, VERIFICATION)
  end

  test "the captured clarification publishes a cited explanation and cannot replace the prior check" do
    turn = CAPTURE.fetch("264")
    episode = episode_before(turn)
    perception, decision = interpret(turn, episode)
    reduce(episode, turn, perception, decision)
    pending = episode.pending_question.deep_dup
    replies = episode.replies.deep_dup
    session = context(episode, turn, perception)
    offer = Rag::NextStep.offer(episode: episode, outcome: session.check_outcome, diagnosis: perception.diagnosis)
    assert_equal [ "repetir" ], offer.fetch(:actions)

    draft = <<~TEXT
      #{recommendation_draft}

      Comprobación: Si aplica la corrección, compruebe el SDI durante los viajes controlados y consulte si se registró un S03 nuevo.
      El LED puede complementar la comprobación.

      <seguimiento accion="nueva" finalidad="diagnostico" motivo_pregunta="Otra lectura" origen="terreno">¿Qué otro indicador se enciende?</seguimiento>
    TEXT
    result = publish(draft, episode, turn, session)

    assert_recommendation(result)
    assert_includes result.fetch(:answer), "viajes controlados"
    assert_includes result.fetch(:answer), "se registró un S03 nuevo"
    assert_not_includes result.fetch(:answer), "Qué otro indicador"
    assert_equal :repeat, result.fetch(:next_step).action
    assert_nil Rag::ActiveEpisodeTurn.apply_next_step!(episode, result.fetch(:next_step), turn.fetch("correlation_id"))
    assert_equal pending.except("asked_cid"), episode.pending_question.except("asked_cid")
    assert_equal replies, episode.replies
    assert_equal [ "p3" ], Rag::AnswerContract.open_parts(episode).pluck("id")
    spoken = assert_spoken(result, episode, turn, session, pending.fetch("question"))
    assert_includes spoken, "si se registró un S03 nuevo"

    report = {
      "message" => "Tras restituir los cables, el SDI dejó de parpadear y el LED se apagó. No apareció un S03 nuevo.",
      "correlation_id" => "query:reported-test",
      "interpreter_raw" => turn.fetch("interpreter_raw").merge(
        "move" => "answer_pending", "clarification_target" => nil, "observations" => [ 0, 1 ],
        "replies" => [ { "part_id" => "p3", "state" => "complete", "spans" => [ 0, 1 ], "missing" => [] } ]
      )
    }
    perception, decision = interpret(report, episode)
    assert_equal "answer_pending", perception.move
    reduce(episode, report, perception, decision)
    assert_equal "complete", Rag::AnswerContract.part_state(episode, "p3")
    assert_empty Rag::AnswerContract.open_parts(episode)
  end

  test "completed SDI and event checks close the replay with the auxiliary LED unverified" do
    episode, turn, session = followup_result(event_checked: true)
    assert_equal "complete", Rag::AnswerContract.part_state(episode, "p3")
    assert_empty Rag::AnswerContract.required_checks(episode)
    assert_equal [ "No observé el LED 3 de DOWN." ], session.check_outcome.unverified.map(&:text)

    draft = <<~TEXT
      Resultado: El SDI se mantuvo estable en ambos viajes. No apareció ningún S03 nuevo.

      Manual: La fila S03 indica «Los canales A y B del encoder de rescate están cambiados» [6].

      Sin verificar: El LED 3 de DOWN quedó sin verificar.

      <seguimiento accion="nueva" finalidad="diagnostico" motivo_pregunta="Revisar el registro" origen="terreno">¿Apareció un evento distinto de S03?</seguimiento>
    TEXT
    result = publish(draft, episode, turn, session)
    assert result.dig(:companion_publication, "accepted"), result.fetch(:companion_publication).inspect
    assert_equal :close, result.fetch(:next_step).action
    assert_includes result.fetch(:answer), "No apareció ningún S03 nuevo"
    assert_not_includes result.fetch(:answer), "evento distinto"
    assert_nil Rag::ActiveEpisodeTurn.apply_next_step!(episode, result.fetch(:next_step), turn.fetch("correlation_id"))
    assert_nil episode.pending_question
    assert_equal "complete", Rag::AnswerContract.part_state(episode, "p3")

    session.active_episode = episode.to_h
    spoken = FieldCases::SpokenAnswer.call(result.fetch(:answer), session: session,
      correlation_id: turn.fetch("correlation_id"), locale: :es)
    assert_includes spoken, "El SDI se mantuvo estable"
    assert_includes spoken, "No apareció ningún S03 nuevo"
    assert_includes spoken, "El LED 3 de DOWN quedó sin verificar"
    assert_not_includes spoken, "evento distinto"
  end

  test "a stable SDI and an unobserved LED cannot close the test without a fresh event result" do
    episode, turn, session = followup_result(event_checked: false)
    assert_equal "partial", Rag::AnswerContract.part_state(episode, "p3")
    assert_equal [ "p3" ], Rag::AnswerContract.required_checks(episode).pluck("part_id")
    offer = Rag::NextStep.offer(episode: episode, outcome: session.check_outcome,
      diagnosis: session.diagnostic_turn_for(turn.fetch("correlation_id")))
    assert_not_includes offer.fetch(:actions), "cerrar"

    result = publish("El SDI se mantuvo estable en ambos viajes.\n\n<seguimiento accion=\"cerrar\"></seguimiento>",
      episode, turn, session)
    assert_equal :repeat, result.fetch(:next_step).action
    assert_equal "q3", result.fetch(:pending_question).fetch("id")
  end

  private

  def followup_result(event_checked:)
    episode = episode_before(CAPTURE.fetch("264"))
    question = "¿El SDI dejó de parpadear en ambas direcciones, el LED 3 de DOWN se apagó y apareció un S03 nuevo?"
    episode.pending_question["question"] = question
    episode.pending_question["parts"].first["text"] = question
    result = event_checked ? "Revisé el registro al terminar y no apareció ningún S03 nuevo." : "Todavía no revisé el registro."
    turn = {
      "message" => "Restituí el cableado registrado. Hice un viaje controlado en subida y otro en bajada. " \
        "El SDI se mantuvo estable en ambos viajes. #{result} No observé el LED 3 de DOWN.",
      "correlation_id" => "query:followup-result",
      "interpreter_raw" => CAPTURE.fetch("264").fetch("interpreter_raw").merge(
        "move" => "answer_pending", "clarification_target" => nil,
        "symptom" => { "status" => "cleared_in_test", "test_span" => 1, "symptom_span" => 2 },
        "checks" => [ { "span" => 4, "status" => "not_done", "result_span" => -1 } ],
        "replies" => [ { "part_id" => "p3", "state" => (event_checked ? "complete" : "partial"),
                        "spans" => (event_checked ? [ 2, 3 ] : [ 2 ]), "missing" => (event_checked ? [] : [ "S03 nuevo" ]) } ]
      )
    }
    perception, decision = interpret(turn, episode)
    assert_equal "answer_pending", perception.move
    reduce(episode, turn, perception, decision)
    session = context(episode, turn, perception)
    session.send(:remember_diagnostic_turn, turn.fetch("correlation_id"), perception.diagnosis)
    [ episode, turn, session ]
  end

  def reduce(episode, turn, perception, decision)
    Rag::WorkContextReducer.apply!(episode: episode, perception: perception, decision: decision,
      turn: turn.fetch("message"), correlation_id: turn.fetch("correlation_id"), now: Time.current)
  end

  def context(episode, turn, perception = nil)
    history = (CAPTURE.fetch("history") + [ CAPTURE.fetch("263") ]).flat_map do |row|
      [ { "role" => "user", "content" => row.fetch("message"), "correlation_id" => row.fetch("correlation_id") },
        { "role" => "assistant", "content" => row.fetch("published_text"), "correlation_id" => row.fetch("correlation_id") } ]
    end
    session = FieldCases::TurnContext.new(active_episode: episode.to_h, conversation_history: history)
    session.check_outcome = Rag::CheckOutcome.new(episode: episode, session: session,
      correlation_id: turn.fetch("correlation_id"), perception_move: perception&.move, report: episode.answer_report)
    session
  end

  def recommendation_draft
    "Recomendación: #{RECOMMENDATION.delete_suffix('.')} para recuperar el cableado registrado.\n\n" \
      'La fila S03 indica «intercambiar entre sí los cables, en el conector P7.4 por el P7.5 de la SPBC_III» [6].'
  end

  def publish(draft, episode, turn, session)
    service = BedrockRagService.allocate
    service.instance_variable_set(:@companion_direct_turn, true)
    service.instance_variable_set(:@citation_processor, Bedrock::CitationProcessor.new)
    source = CAPTURE.fetch("263").fetch("source")
    chunks = Array.new(5) { |index| { case_number: index + 1, case_gap: true } }
    chunks << { case_number: source.fetch("number"), content: source.fetch("row"),
                bedrock_source_uri: source.fetch("uri"), metadata: source.fetch("metadata") }
    service.send(:finish_companion_turn_generation, question: turn.fetch("message"), raw_answer: draft,
      chunks: chunks, response_locale: :es, retrieval: {}, stop_reason: "end_turn", episode: episode,
      technician_texts: [ turn.fetch("message"), CAPTURE.fetch("263").fetch("message") ],
      manufacturer: "Otis", correlation_id: turn.fetch("correlation_id"), conv_session: session)
  end

  def assert_recommendation(result)
    assert result.dig(:companion_publication, "accepted"), result[:companion_publication].inspect
    assert_includes result.fetch(:answer), RECOMMENDATION.delete_suffix(".")
    assert_includes result.fetch(:answer), "para recuperar el cableado registrado"
    citation = result.fetch(:citations).find { |row| row.fetch(:number) == 6 }
    assert_equal 2, citation.fetch(:page)
    assert_includes citation.fetch(:title), "p124-245"
  end

  def assert_spoken(result, episode, turn, session, question)
    session.active_episode = episode.to_h
    spoken = FieldCases::SpokenAnswer.call(result.fetch(:answer), session: session,
      correlation_id: turn.fetch("correlation_id"), locale: :es)

    assert_includes spoken, RECOMMENDATION.delete_suffix(".")
    assert_includes spoken, question
    assert_not_includes spoken, "Danebo aplazó"
    assert_not_includes spoken, "no la recomiendo"
    spoken
  end

  def episode_before(turn)
    checkpoint = turn.fetch("episode_before")
    Rag::ActiveEpisode.parse(checkpoint, now: Time.iso8601(checkpoint.fetch("updated_at")))
  end

  def interpret(turn, episode)
    text = turn.fetch("message")
    indexed = Rag::NumberedPerception.new(turn.fetch("interpreter_raw"), spans: Rag::TurnSpans.new(text),
      episode: episode, turn: text, explicit_case: true)
    assert_empty indexed.errors
    perception = Rag::TurnPerception.build(indexed.payload, turn: text, episode: episode,
      catalog: nil, viewer_account: nil, indexed: indexed)
    decision = Rag::RoutePolicy.call(previous: episode, perception: perception, focus_count: 2, turn: text)
    [ perception, decision ]
  end
end
