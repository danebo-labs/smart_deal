# frozen_string_literal: true

# Replays one captured field-case turn through the production path without a
# model call: the captured interpreter output is numbered and reduced, the
# captured draft is published, the decided next step is applied to the
# episode and the speech is read from the stored episode. Only the model
# output (interpreter tool input, generator draft) comes from the capture; every
# rule between them is the real code.
module CaseCaptureReplay
  Replay = Struct.new(:turn, :episode_before, :perception, :decision, :episode, :session, :result,
                      :apply_error, :spoken, :stored, keyword_init: true) do
    def answer
      result.fetch(:answer)
    end

    def next_step
      result.fetch(:next_step)
    end

    def pending
      episode.pending_question
    end
  end

  def self.load_capture(name)
    JSON.parse(Rails.root.join("test/fixtures/files/field_companion/#{name}").read)
  end

  delegate :load_capture, to: :CaseCaptureReplay

  def episode_from(checkpoint)
    Rag::ActiveEpisode.parse(checkpoint, now: Time.iso8601(checkpoint.fetch("updated_at")))
  end

  def perceive(message, raw, episode)
    indexed = Rag::NumberedPerception.new(raw, spans: Rag::TurnSpans.new(message),
      episode: episode, turn: message, explicit_case: true)
    assert_empty indexed.errors
    perception = Rag::TurnPerception.build(indexed.payload, turn: message, episode: episode,
      catalog: nil, viewer_account: nil, indexed: indexed)
    decision = Rag::RoutePolicy.call(previous: episode, perception: perception, focus_count: 2, turn: message)
    [ perception, decision ]
  end

  def history_rows(rows)
    rows.flat_map do |row|
      [ { "role" => "user", "content" => row.fetch("message"), "correlation_id" => row.fetch("correlation_id") },
        { "role" => "assistant", "content" => row.fetch("published"), "correlation_id" => row.fetch("correlation_id") } ]
    end
  end

  def capture_chunks(sources)
    top = sources.map { |source| source.fetch("number") }.max.to_i
    by_number = sources.index_by { |source| source.fetch("number") }
    (1..top).map do |number|
      source = by_number[number]
      next { case_number: number, case_gap: true } unless source

      { case_number: number, content: source.fetch("row"), bedrock_source_uri: source.fetch("uri"),
        metadata: source.fetch("metadata").compact }
    end
  end

  # turn: a captured turn. Overrides replace the captured model output.
  def replay_turn(turn, history: [], raw: nil, message: nil, draft: nil, manufacturer: "Otis", technician_texts: nil, from: nil)
    message ||= turn.fetch("message")
    cid = turn.fetch("correlation_id")
    # from: the stored episode of the previous replayed turn, so a chain of
    # turns is judged on the state this code produced and not on the capture.
    checkpoint = from || turn.fetch("episode_before")
    now = Time.iso8601(checkpoint.fetch("updated_at"))
    replay = nil
    travel_to now do
      episode = episode_from(checkpoint)
      before = episode.to_h
      perception, decision = perceive(message, raw || turn.fetch("interpreter_raw"), episode)
      Rag::WorkContextReducer.apply!(episode: episode, perception: perception, decision: decision,
        turn: message, correlation_id: cid, now: now)
      session = FieldCases::TurnContext.new(active_episode: episode.to_h, conversation_history: history_rows(history))
      session.check_outcome = Rag::CheckOutcome.new(episode: episode, session: session, correlation_id: cid,
        perception_move: perception.move, report: episode.answer_report)
      session.send(:remember_diagnostic_turn, cid, perception.diagnosis)
      result = publish_draft(draft || turn.fetch("draft"), turn: turn, message: message, episode: episode, session: session,
        manufacturer: manufacturer, technician_texts: technician_texts || [ message ] + history.pluck("message"))
      error = nil
      if result[:next_step]
        error = Rag::ActiveEpisodeTurn.apply_next_step!(episode, result.fetch(:next_step), cid)
      end
      session.active_episode = episode.to_h
      session.check_outcome = Rag::CheckOutcome.current(episode: episode, session: session, correlation_id: cid) if error.nil?
      spoken = FieldCases::SpokenAnswer.call(result.fetch(:answer), session: session, correlation_id: cid, locale: :es,
        repeated_question: (result[:next_step]&.repeat? ? result[:next_step].line : nil))
      replay = Replay.new(turn: turn, episode_before: before, perception: perception, decision: decision, episode: episode,
        session: session, result: result, apply_error: error, spoken: spoken, stored: Rag::ActiveEpisode.parse(episode.to_h, now: now))
    end
    replay
  end

  def publish_draft(draft, turn:, message:, episode:, session:, manufacturer:, technician_texts:)
    service = BedrockRagService.allocate
    service.instance_variable_set(:@companion_direct_turn, true)
    service.instance_variable_set(:@citation_processor, Bedrock::CitationProcessor.new)
    service.send(:finish_companion_turn_generation, question: message, raw_answer: draft,
      chunks: capture_chunks(turn.fetch("sources")), response_locale: :es, retrieval: {}, stop_reason: "end_turn",
      episode: episode, technician_texts: technician_texts, manufacturer: manufacturer,
      correlation_id: turn.fetch("correlation_id"), conv_session: session)
  end
end
