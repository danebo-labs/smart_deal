# frozen_string_literal: true

require "test_helper"
require "support/numbered_interpreter_fixture"

class Rag::FieldCompanionStepZeroTest < ActiveSupport::TestCase
  CAPTURES = {
    120 => "thyssen_case120_live_20261124T181108Z",
    121 => "otis_case121_live_20261124T192919Z",
    122 => "thyssen_case122_live_20261124T193209Z"
  }.transform_values do |stem|
    fixture = Rails.root.join("test/fixtures/files/field_companion/#{stem}.json")
    JSON.parse(fixture.read).fetch("turns").transform_values { |turn| turn.merge("fixture_path" => fixture) }
  end.freeze

  class CapturedInterpreter
    attr_reader :requests, :schemas

    def initialize(turn, outputs: nil)
      @outputs = outputs || [ turn.fetch("tool") ]
      @fixture = turn.fetch("fixture_path")
      @requests = []
      @schemas = []
    end

    def converse(params)
      index = @requests.size
      @requests << params.dig(:messages, 0, :content, 0, :text)
      @schemas << params.dig(:tool_config, :tools, 0, :tool_spec, :input_schema)
      request = JSON.parse(@requests.last)
      output = @outputs.fetch(index)
      output = output.call(request) if output.respond_to?(:call)
      output = NumberedInterpreterFixture.adapt(output, request, fixture: @fixture)
      block = { "tool_use" => { "name" => "turn_perception", "input" => output } }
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
  test "Otis T2 without an accepted deferral repeats DOS and explains what is missing" do
    with_contextual_replay do
      turn, before, published, reloaded, events = replay(121, "t2")
      candidate = Rag::FollowupQuestion.extract(turn.fetch("raw_draft")).question
      old_question = before.pending_question.fetch("question")

      assert_not_equal old_question, candidate
      veto = events.find { |row| row["kind"] == "companion_followup" && row["question"] == candidate }
      assert_equal [ false, "invalid_action", "repeat" ], veto.values_at("accepted", "reason", "action")
      assert_not_includes published, I18n.t("rag.next_step_missing", locale: :es)
      assert_equal old_question, turn.dig("live", "asked_again")
      assert_equal old_question, Rag::PendingQuestion.question_in(published)
      assert_equal before.pending_question.values_at("id", "question"), reloaded.pending_question.values_at("id", "question")
      assert_equal turn.fetch("correlation_id"), reloaded.pending_question.fetch("asked_cid")
    end
  end

  test "Otis T5 repeats the published DOS pending with the same identifiers" do
    with_contextual_replay do
      turn, before, published, reloaded, _events, client = replay(121, "t5")

      assert_equal before.pending_question.fetch("question"), Rag::PendingQuestion.question_in(published)
      assert_nil turn.dig("live", "asked_again")
      assert_equal before.pending_question.except("asked_cid"), reloaded.pending_question.except("asked_cid")
      assert_equal turn.fetch("correlation_id"), reloaded.pending_question.fetch("asked_cid")
      assert_equal 1, client.requests.size
    end
  end

  test "Otis T2 defers DOS with a numbered source and T3 projects the decision separately" do
    with_contextual_replay do
      original = CAPTURES.fetch(121).fetch("t2").fetch("raw_draft")
      draft = original.sub('<seguimiento ', '<seguimiento accion="nueva" aplaza="q1.p1" motivo="El estado de cierre distingue la rama pertinente [1]." motivo_pregunta="Distingue qué señal de cierre falta." ')
      turn, before, published, reloaded, events = replay(121, "t2", draft: draft)
      row = reloaded.replies.find { |reply| reply["state"] == "deferred" }

      assert row, events.select { |event| event["kind"] == "companion_followup" }.inspect
      assert_equal %w[q1 p1 manual 22], row.values_at("q", "p", "src", "page")
      assert_equal turn.fetch("sources").first.fetch("document_uri"), row.fetch("doc")
      assert_equal [ turn.fetch("correlation_id"), before.pending_question["asked_cid"] ], row.values_at("cid", "asked_cid")
      assert_includes row.fetch("why"), "[1]"
      assert_includes published, "DCL, DFC o DW"
      assert_equal Rag::PendingQuestion.question_in(published), reloaded.pending_question.fetch("question")
      assert_equal "Distingue qué señal de cierre falta.", reloaded.pending_question.fetch("why")
      assert_equal %w[q2 p2], [ reloaded.pending_question["id"], reloaded.pending_question.dig("parts", 0, "id") ]

      t3 = CAPTURES.fetch(121).fetch("t3")
      travel_to(Time.iso8601(t3.fetch("at"))) do
        session = FieldCases::TurnContext.new(active_episode: reloaded.to_h, conversation_history: [])
        prior_question = before.pending_question.fetch("question")
        session.define_singleton_method(:case_turn_reference) do |cid|
          { published: prior_question } if cid == row["asked_cid"]
        end
        prepared = Rag::CompanionDirectAnswer.prepare(
          raw_question: t3.fetch("message"), chunks: chunks(t3), episode: reloaded,
          session: session, correlation_id: t3.fetch("correlation_id")
        )
        assert_match(/DOS.*aplazada por Danebo/, prepared.user)
        assert_match(/DCL.*Motivo de la pregunta/, prepared.user)
        assert_not_includes prepared.user, "indispensable"
        assert_not_includes prepared.user, "Declarado por el técnico como no verificado"
        assert_includes prepared.user, '<seguimiento accion="repetir"'
        assert_includes prepared.user, 'aplaza="q2.p2"'
      end

      output = lambda do |request|
        numbered = adapt_capture(CAPTURES.fetch(121).fetch("t6"), request)
        spans = request.dig("work_context", "spans")
        numbered.merge(
          "move" => "answer_pending",
          "replies" => [ reply("p2", "unknown", spans, "No verifique DCL") ],
          "symptom" => { "status" => "cleared_in_test",
            "symptom_span" => exact_index(spans, "el 0102 no volvió a aparecer durante la prueba"),
            "test_span" => exact_index(spans, "la puerta completo el cierre") }
        )
      end
      _last, _before, final_text, final_state, _events, client = replay(121, "t6", prior: reloaded, outputs: [ output ])
      assert_equal 1, client.requests.size
      bytes = JSON.generate(final_state.to_h).bytesize
      assert_operator bytes, :<=, Rag::ActiveEpisode.max_bytes
      assert_equal 1, final_state.replies.count { |item| item["state"] == "deferred" }
      assert_nil Rag::PendingQuestion.question_in(final_text)
      assert_nil final_state.pending_question
    end
  end

  test "Otis T6 does not record DCL against the DOS check" do
    with_contextual_replay do
      output = lambda do |request|
        numbered = adapt_capture(CAPTURES.fetch(121).fetch("t6"), request)
        spans = request.dig("work_context", "spans")
        numbered.merge("move" => "answer_pending", "replies" => [
          reply("p1", "unknown", spans, "No verifique DCL")
        ])
      end
      turn, before, _published, reloaded, events = replay(121, "t6", outputs: [ output, output ])

      assert_includes before.pending_question.fetch("question"), "DOS"
      assert_equal before.replies, reloaded.replies
      assert_not reloaded.replies.any? { |row| row["cid"] == turn.fetch("correlation_id") }
      assert reloaded.checks.any? { |row| row["subject"] == "No verifique DCL" && row["status"] == "not_done" }
      assert_equal [ "first", "repair" ], invalid_events(events).pluck("stage")
      invalid_events(events).each { |row| assert_includes row.fetch("reasons").pluck("reason"), "subject_mismatch" }
    end
  end

  test "Thyssen T5 repairs once and retains the symptom when the reply is still missing" do
    with_contextual_replay do
      output = lambda do |request|
        turn = CAPTURES.fetch(122).fetch("t5")
        numbered = adapt_capture(turn, request)
        spans = request.dig("work_context", "spans")
        numbered.merge("move" => "answer_pending", "symptom" => cleared(spans)).except("replies")
      end
      turn, before, published, reloaded, events, client, perception = replay(122, "t5", outputs: [ output, output ])
      question = before.pending_question.fetch("question")

      assert_equal 2, client.requests.size
      assert_equal client.schemas.first, client.schemas.last
      assert_equal invalid_events(events).first.fetch("reasons"), JSON.parse(client.requests.last).dig("repair", "errors")
      assert_equal [ "first", "repair" ], invalid_events(events).pluck("stage")
      assert_includes invalid_events(events).last.fetch("reasons").pluck("reason"), "invalid_shape"
      drops = events.select { |row| row["kind"] == "interpreter_field_drops" }.flat_map { |row| row.fetch("field_drops") }
      assert_includes drops, { "field" => "move", "reason" => "answer_pending_without_reply" }
      assert_equal [ "cleared_in_test", "EA desapareció", "la maniobra se completa" ],
        perception.diagnosis.to_trace.values_at("status", "symptom", "test")
      assert_equal before.replies, reloaded.replies
      assert_nil Rag::AnswerContract.part_state(reloaded, "p3")
      assert_nil Rag::PendingQuestion.question_in(turn.fetch("raw_draft"))
      assert_equal question, turn.dig("live", "asked_again")
      assert_equal question, Rag::PendingQuestion.question_in(published)
      assert_not_includes published, I18n.t("rag.next_step_missing", locale: :es)
      assert_equal before.pending_question.values_at("id", "question"), reloaded.pending_question.values_at("id", "question")
      assert_equal turn.fetch("correlation_id"), reloaded.pending_question.fetch("asked_cid")
    end
  end

  test "Thyssen 122 T5 closes with no question after q3 is recorded" do
    with_contextual_replay do
      output = lambda do |request|
        numbered = adapt_capture(CAPTURES.fetch(122).fetch("t5"), request)
        spans = request.dig("work_context", "spans")
        numbered.merge("move" => "answer_pending", "symptom" => cleared(spans),
          "replies" => [ reply("p3", "complete", spans, "no cerraba eléctricamente") ])
      end
      draft = CAPTURES.fetch(122).fetch("t5").fetch("raw_draft") + "\n" + '<seguimiento accion="cerrar"></seguimiento>'
      _turn, _before, published, reloaded, events = replay(122, "t5", outputs: [ output ], draft: draft)
      assert_equal "complete", Rag::AnswerContract.part_state(reloaded, "p3")
      assert_nil Rag::PendingQuestion.question_in(published)
      assert_nil reloaded.pending_question
      assert_equal [ true, "close" ], events.find { |row| row["kind"] == "companion_followup" }.values_at("accepted", "action")
    end
  end

  test "Thyssen 120 T5 records the numbered contact result and reloads q3 complete" do
    with_contextual_replay do
      output = lambda do |request|
        numbered = adapt_capture(CAPTURES.fetch(120).fetch("t5"), request)
        spans = request.dig("work_context", "spans")
        numbered.merge("move" => "answer_pending", "symptom" => cleared(spans),
          "replies" => [ reply("p3", "complete", spans, "no cerraba eléctricamente") ])
      end
      turn, _before, _published, episode, events, client, perception = replay(120, "t5", outputs: [ output ])
      row = episode.replies.find { |item| item["cid"] == turn.fetch("correlation_id") }

      assert_equal 1, client.requests.size
      assert_equal %w[q3 p3 complete], row.values_at("q", "p", "state")
      assert_equal "no cerraba eléctricamente", Rag::AnswerContract.reply_slice(row, turn.fetch("message"))
      assert_equal "cleared_in_test", perception.diagnosis.status
      assert_empty perception.adjustments.select { |item| item["rule"].start_with?("bind_") }
      assert_empty invalid_events(events)
    end
  end

  test "a correction to an out of range index records the repaired reply" do
    with_contextual_replay do
      valid = lambda do |request|
        numbered = adapt_capture(CAPTURES.fetch(120).fetch("t5"), request)
        spans = request.dig("work_context", "spans")
        numbered.merge("move" => "answer_pending", "symptom" => cleared(spans),
          "replies" => [ reply("p3", "complete", spans, "no cerraba eléctricamente") ])
      end
      invalid = lambda do |request|
        tool = valid.call(request)
        tool.fetch("replies").sole["spans"] = [ request.dig("work_context", "spans").length ]
        tool
      end
      _turn, _before, _published, episode, events, client = replay(120, "t5", outputs: [ invalid, valid ])

      assert_equal 2, client.requests.size
      assert_equal client.schemas.first, client.schemas.last
      assert_equal [ "first" ], invalid_events(events).pluck("stage")
      assert_includes invalid_events(events).sole.fetch("reasons").pluck("reason"), "invalid_span"
      assert_equal "complete", Rag::AnswerContract.part_state(episode, "p3")
    end
  end

  test "Otis T3 sends the accepted guide photo as bounded numbered fragments" do
    with_contextual_replay do
      turn = CAPTURES.fetch(121).fetch("t3")
      vision = turn.fetch("vision_reading")
      observation = FieldPhotoObservation.from_analysis(parsed: vision, model_id: "offline",
        target_visible: vision["target_visible"], relevance_to_goal: vision["relevance_to_goal"], include_summary: true)
      photo = Rag::ActivePhotoContext.from_observation(field_photo_id: 1, observation: observation,
        correlation_id: turn.fetch("correlation_id"), current_turn: true)
      now = Time.iso8601(turn.fetch("at"))
      travel_to(now) do
        episode = Rag::ActiveEpisode.parse(turn.fetch("episode_before"), now: now)
        output = lambda do |request|
          tool = { "move" => "report", "assertions" => [], "observations" => [] }
          NumberedInterpreterFixture.adapt(tool, request)
        end
        client, _perception, _session, _events = interpret(turn, episode, outputs: [ output ], photo: photo)
        context = JSON.parse(client.requests.sole).fetch("work_context")
        spans = context.fetch("spans")
        visual = spans.select { |span| span["source"] == "photo" }
        assert_equal (0...spans.length).to_a, spans.pluck("index")
        assert visual.any? { |span| span["text"].include?("acumulación de suciedad") }
        assert visual.all? { |span| span["text"].length <= 180 }
        assert observation.fetch("observed_summary").end_with?("superficie.")
        assert_equal %w[p1 diagnostic], context.fetch("open_checks").sole.values_at("part_id", "purpose")
      end
    end
  end

  test "a valid interpretation of an open check is captured once without a review" do
    turn = CAPTURES.fetch(121).fetch("t2")
    now = Time.iso8601(turn.fetch("at"))
    travel_to(now) do
      episode = Rag::ActiveEpisode.parse(turn.fetch("episode_before"), now: now)
      client, _perception, _session, events = interpret(turn, episode)
      responses = events.select { |row| row["kind"] == "interpreter_response" }

      assert episode.pending_question
      assert_equal 1, client.requests.size
      latency = responses.sole.fetch("latency_ms")
      assert_kind_of Integer, latency
      assert_operator latency, :>=, 0
      assert_empty invalid_events(events)
      assert_empty events.select { |row| row["kind"] == "diagnostic_review" }
    end
  end

  private

  def with_contextual_replay(&block)
    with_check_outcome_flag("true") { isolate_env("HAIKU_QUERY_ANALYSIS_MODE", "owner", &block) }
  end

  def adapt_capture(turn, request)
    NumberedInterpreterFixture.adapt(turn.fetch("tool"), request, fixture: turn.fetch("fixture_path"))
  end

  def invalid_events(events)
    events.select { |row| row["kind"] == "interpreter_invalid" }
  end

  def reply(part, state, spans, text)
    { "part_id" => part, "state" => state, "spans" => [ exact_index(spans, text) ], "missing" => [] }
  end

  def cleared(spans)
    { "status" => "cleared_in_test", "symptom_span" => exact_index(spans, "EA desapareció"),
      "test_span" => exact_index(spans, "la maniobra se completa") }
  end

  def exact_index(spans, text)
    spans.find { |span| span["source"] == "technician" && span["text"] == text }.fetch("index")
  end

  def replay(case_id, label, outputs: nil, draft: nil, prior: nil)
    turn = CAPTURES.fetch(case_id).fetch(label)
    now = Time.iso8601(turn.fetch("at"))
    correlation_id = turn.fetch("correlation_id")
    message = turn.fetch("message")
    travel_to(now) do
      before = Rag::ActiveEpisode.parse(turn.fetch("episode_before"), now: now)
      episode = before.fork
      if prior
        episode.replies = prior.replies.deep_dup
        episode.id_seq = prior.id_seq.deep_dup
        episode.pending_question = prior.pending_question.deep_dup
      end
      client, perception, session, interpretation = interpret(turn, episode, outputs: outputs)
      route = Rag::RoutePolicy.call(previous: episode, perception: perception, turn: message, focus_count: 1)
      Rag::WorkContextReducer.apply!(
        episode: episode, perception: perception, decision: route, turn: message, correlation_id: correlation_id, now: now
      )
      session.send(:remember_diagnostic_turn, correlation_id, perception.diagnosis)

      result = nil
      publication = Rag::ValidationCapture.capture { result = publish(turn, episode, session, draft: draft) }
      published = result.fetch(:answer)
      stored = Rag::ActiveEpisodeTurn.apply_assistant(
        state: episode, text: published, correlation_id: correlation_id, pending_question: result[:pending_question], next_step: result[:next_step], now: now
      ).state
      reloaded = Rag::ActiveEpisode.parse(JSON.parse(JSON.generate(stored)), now: now)
      [ turn, before, published, reloaded, interpretation + publication, client, perception ]
    end
  end

  def interpret(turn, episode, outputs: nil, photo: nil)
    client = CapturedInterpreter.new(turn, outputs: outputs)
    session = FieldCases::TurnContext.new(conversation_history: [], active_episode: episode.to_h)
    result = nil
    events = Rag::ValidationCapture.capture do
      result = Rag::TurnInterpreter.call(
        turn: turn.fetch("message"), episode: episode, viewer_account: nil,
        correlation_id: turn.fetch("correlation_id"), client: client, session: session, active_photo_context: photo
      )
    end
    assert_equal "ok", result.status, result.inspect
    [ client, result.perception, session, events ]
  end

  def publish(turn, episode, session, draft: nil)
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
      :finish_companion_turn_generation, question: message, raw_answer: draft || turn.fetch("raw_draft"),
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
