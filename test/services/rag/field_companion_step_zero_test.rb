# frozen_string_literal: true

require "test_helper"

class Rag::FieldCompanionStepZeroTest < ActiveSupport::TestCase
  CAPTURES = {
    120 => "thyssen_case120_live_20261124T181108Z",
    121 => "otis_case121_live_20261124T192919Z",
    122 => "thyssen_case122_live_20261124T193209Z"
  }.transform_values do |stem|
    JSON.parse(Rails.root.join("test/fixtures/files/field_companion/#{stem}.json").read).fetch("turns")
  end.freeze

  class CapturedInterpreter
    attr_reader :requests

    def initialize(turn)
      @outputs = turn.values_at("tool", "review").compact
      @requests = []
    end

    def converse(params)
      index = @requests.size
      @requests << params.dig(:messages, 0, :content, 0, :text)
      block = { "tool_use" => { "name" => "turn_perception", "input" => @outputs.fetch(index) } }
      message = Struct.new(:content).new([ block ])
      Struct.new(:output, :usage, :stop_reason).new(Struct.new(:message).new(message), {}, "tool_use")
    end
  end

  test "all captured turns load with their original inputs and reloaded state" do
    assert_equal %w[t4 t5], CAPTURES.fetch(120).keys
    assert_equal %w[t1 t2 t3 t4 t5 t6], CAPTURES.fetch(121).keys
    assert_equal %w[t1 t2 t3 t4 t5], CAPTURES.fetch(122).keys

    CAPTURES.each_value do |turns|
      turns.each_value do |turn|
        now = Time.iso8601(turn.fetch("at"))
        live = turn.fetch("live")
        assert turn.fetch("message").present?
        assert turn.fetch("raw_draft").present?
        assert_kind_of Hash, turn.fetch("tool")
        assert turn.key?("review")
        assert_equal turn.fetch("correlation_id").start_with?("photo:"), turn.fetch("vision_reading").is_a?(Hash)
        assert_kind_of Hash, turn.fetch("episode_before")
        assert live.fetch("published").present?
        reloaded = Rag::ActiveEpisode.parse(live.fetch("episode_reloaded"), now: now)
        assert_not reloaded.blank?
        assert_equal live.fetch("pending").to_h, reloaded.pending_question.to_h
      end
    end
  end

  # The published artifacts were captured with the contextual path enabled.
  test "Otis T2 vetoes the new question and republishes DOS" do
    with_contextual_replay do
      turn, before, published, reloaded, events = replay(121, "t2")
      candidate = Rag::FollowupQuestion.extract(turn.fetch("raw_draft")).question
      old_question = before.pending_question.fetch("question")

      assert_not_equal old_question, candidate
      veto = events.find { |row| row["kind"] == "companion_followup" && row["question"] == candidate }
      assert_equal [ false, "pending_check_unresolved" ], veto.values_at("accepted", "reason")
      assert_equal old_question, turn.dig("live", "asked_again")
      assert_equal old_question, Rag::PendingQuestion.question_in(published)
      assert_equal before.pending_question.values_at("id", "question"), reloaded.pending_question.values_at("id", "question")
      assert_equal turn.fetch("correlation_id"), reloaded.pending_question.fetch("asked_cid")
    end
  end

  test "Otis T5 publishes with no question and reloads the earlier DOS pending" do
    with_contextual_replay do
      turn, before, published, reloaded, events = replay(121, "t5")

      assert_nil Rag::PendingQuestion.question_in(published)
      assert_nil turn.dig("live", "asked_again")
      assert_equal before.pending_question, reloaded.pending_question
      assert_equal turn.dig("live", "pending"), reloaded.pending_question
      assert_equal false, review_decision(events).fetch("applied")
    end
  end

  test "Otis T6 settles the DOS part as unknown using the DCL quote" do
    with_contextual_replay do
      turn, before, _published, reloaded, events = replay(121, "t6")
      question = before.pending_question
      reply = reloaded.replies.find { |row| row["cid"] == turn.fetch("correlation_id") }

      assert_includes question.fetch("question"), "DOS"
      assert_equal [ question.fetch("id"), question.fetch("parts").sole.fetch("id"), "unknown" ], reply.values_at("q", "p", "state")
      assert_equal "No verifique DCL", Rag::AnswerContract.reply_slice(reply, turn.fetch("message"))
      assert_equal turn.dig("live", "episode_reloaded", "replies"), reloaded.replies
      assert_nil reloaded.pending_question
      assert_equal true, review_decision(events).fetch("applied")
    end
  end

  test "Thyssen T5 republishes the earlier question after the closure in the draft" do
    with_contextual_replay do
      turn, before, published, reloaded, events = replay(122, "t5")
      question = before.pending_question.fetch("question")
      result = "la maniobra se completó"

      assert_nil Rag::PendingQuestion.question_in(turn.fetch("raw_draft"))
      assert_equal question, turn.dig("live", "asked_again")
      assert_equal question, Rag::PendingQuestion.question_in(published)
      assert_operator published.index(result), :<, published.index(question)
      assert_equal before.pending_question.values_at("id", "question"), reloaded.pending_question.values_at("id", "question")
      assert_equal turn.fetch("correlation_id"), reloaded.pending_question.fetch("asked_cid")
      assert_equal false, review_decision(events).fetch("applied")
    end
  end

  test "the interpreter captures review input sent to the double and separates the durations when enabled" do
    turn = CAPTURES.fetch(121).fetch("t2")
    now = Time.iso8601(turn.fetch("at"))
    travel_to(now) do
      episode = Rag::ActiveEpisode.parse(turn.fetch("episode_before"), now: now)
      client, _perception, _session, events = interpret(turn, episode)
      responses = events.select { |row| row["kind"] == "interpreter_response" }
      reviews = events.select { |row| row["kind"] == "diagnostic_review" }

      assert_equal Rag::CheckOutcomeFlag.enabled? ? 2 : 1, responses.size
      latency = responses.first.fetch("latency_ms")
      assert_kind_of Integer, latency
      assert_operator latency, :>=, 0
      if Rag::CheckOutcomeFlag.enabled?
        request, response, _decision = reviews
        message = request.fetch("message_text")
        assert_equal client.requests.fetch(1), message
        assert_equal turn.fetch("message"), JSON.parse(message).fetch("turn")
        assert_equal episode.pending_question.fetch("question"), JSON.parse(message).fetch("check")
        assert_equal responses.last.fetch("latency_ms"), response.fetch("latency_ms")
        assert_kind_of Integer, response.fetch("latency_ms")
        assert_operator response.fetch("latency_ms"), :>=, 0
      else
        assert_empty reviews
        assert_equal 1, client.requests.size
      end
    end
  end

  private

  def with_contextual_replay(&block)
    with_check_outcome_flag("true") { isolate_env("HAIKU_QUERY_ANALYSIS_MODE", "owner", &block) }
  end

  def review_decision(events)
    events.find { |row| row.values_at("kind", "stage") == [ "diagnostic_review", "decision" ] }
  end

  def replay(case_id, label)
    turn = CAPTURES.fetch(case_id).fetch(label)
    now = Time.iso8601(turn.fetch("at"))
    correlation_id = turn.fetch("correlation_id")
    message = turn.fetch("message")
    travel_to(now) do
      before = Rag::ActiveEpisode.parse(turn.fetch("episode_before"), now: now)
      episode = before.fork
      _client, perception, session, interpretation = interpret(turn, episode)
      route = Rag::RoutePolicy.call(previous: episode, perception: perception, turn: message, focus_count: 1)
      Rag::WorkContextReducer.apply!(
        episode: episode, perception: perception, decision: route, turn: message, correlation_id: correlation_id, now: now
      )
      session.send(:remember_diagnostic_turn, correlation_id, perception.diagnosis)

      result = nil
      publication = Rag::ValidationCapture.capture { result = publish(turn, episode, session) }
      published = result.fetch(:answer)
      stored = Rag::ActiveEpisodeTurn.apply_assistant(
        state: episode, text: published, correlation_id: correlation_id, pending_question: result[:pending_question], now: now
      ).state
      reloaded = Rag::ActiveEpisode.parse(JSON.parse(JSON.generate(stored)), now: now)
      [ turn, before, published, reloaded, interpretation + publication ]
    end
  end

  def interpret(turn, episode)
    client = CapturedInterpreter.new(turn)
    session = FieldCases::TurnContext.new(conversation_history: [], active_episode: episode.to_h)
    result = nil
    events = Rag::ValidationCapture.capture do
      result = Rag::TurnInterpreter.call(
        turn: turn.fetch("message"), episode: episode, viewer_account: nil,
        correlation_id: turn.fetch("correlation_id"), client: client, session: session
      )
    end
    assert_equal "ok", result.status, result.inspect
    [ client, result.perception, session, events ]
  end

  def publish(turn, episode, session)
    service = BedrockRagService.allocate
    service.instance_variable_set(:@companion_direct_turn, true)
    service.instance_variable_set(:@citation_processor, Bedrock::CitationProcessor.new)
    message = turn.fetch("message")
    recorded_pending = episode.pending_question&.dig("question")
    reference_pending = service.send(
      :controller_label_pending, episode, controller: episode.fact("controller"),
      documented_question: recorded_pending, incompatible: false, conv_session: session, locale: :es
    )
    service.send(
      :finish_companion_turn_generation, question: message, raw_answer: turn.fetch("raw_draft"),
      chunks: chunks(turn), response_locale: :es, retrieval: {}, stop_reason: turn.fetch("stop_reason"),
      technician_texts: service.send(:companion_technician_texts, session, episode, message),
      manufacturer: nil, correlation_id: turn.fetch("correlation_id"), reference_pending: reference_pending,
      reference_mode: true, episode: episode, conv_session: session
    )
  end

  def chunks(turn)
    turn.fetch("sources").map do |source|
      {
        content: source.fetch("text"), location_uri: source.fetch("uri"), case_number: source.fetch("n"),
        metadata: {
          "canonical_name" => source.fetch("title"),
          "original_filename" => "#{source.fetch('title')}.pdf",
          "original_source_uri" => source.fetch("document_uri"),
          "page_number" => source.fetch("page")
        }
      }
    end
  end
end
