# frozen_string_literal: true

# Translates old recorded classifier payloads for doubles that now receive the
# numbered schema. The application never reads the old shape on this route.
module NumberedInterpreterFixture
  module_function

  def counts
    @counts ||= { parity: 0, missing_span: 0 }
  end

  def adapt(tool, request, fixture: nil)
    context = request["work_context"]
    return tool unless tool.is_a?(Hash) && context&.key?("spans") && tool.key?("assertions")

    spans = context.fetch("spans")
    turn = request.fetch("turn")
    fixture ||= caller_locations(1, 1).first.path
    replies = Array(tool["part_replies"]).filter_map do |reply|
      source = reply["source"] || "technician"
      index = span_index(spans, reply["quote"], source)
      next unless index && %w[complete partial unknown contradictory].include?(reply["state"])

      { "part_id" => reply["part_id"], "state" => reply["state"], "spans" => [ index ],
        "missing" => Array(reply["missing"]) }
    end
    move = tool.fetch("move")
    move = "report" if move == "answer_pending" && replies.empty?
    diagnosis = tool["diagnosis"].to_h
    symptom = symptom_for(spans, diagnosis)
    observations = tool.fetch("observations").filter_map do |observation|
      recorded_span_index(spans, observation, turn: turn, fixture: fixture, field: "observation")
    end
    checks = Array(tool["checks"]).filter_map do |check|
      limit = Rag::ActiveEpisode::MAX_CHECK_CHARS
      subject = recorded_span_index(spans, check["subject"], turn: turn, fixture: fixture, field: "check subject", max_chars: limit)
      result = recorded_span_index(spans, check["result"], turn: turn, fixture: fixture, field: "check result", max_chars: limit) unless check["result"].nil?
      next unless subject

      { "span" => subject, "status" => check["status"], "result_span" => result || -1 }
    end
    work_evidence = tool["new_work_evidence"]
    work_index = recorded_span_index(spans, work_evidence, turn: turn, fixture: fixture, field: "new work evidence") unless work_evidence.nil?
    {
      "move" => move, "identities" => tool.fetch("assertions"), "observations" => observations,
      "clarification_target" => tool["clarification_target"], "new_work_evidence" => work_index || -1,
      "checks" => checks, "replies" => replies, "symptom" => symptom,
      "search" => Array(diagnosis["search"])
    }
  end

  def symptom_for(spans, diagnosis)
    symptom = span_index(spans, diagnosis["symptom"])
    test = span_index(spans, diagnosis["test"])
    status = diagnosis["status"]
    if !symptom || (status == "cleared_in_test" && (!test || test == symptom))
      status = "undetermined"
    end
    symptom = test = nil if status == "undetermined"
    { "status" => status || "undetermined", "symptom_span" => symptom || -1, "test_span" => test || -1 }
  end

  def span_index(spans, text, source = "technician", max_chars: Rag::ActiveEpisode::MAX_OBSERVATION_CHARS)
    return if text.blank?

    candidates = spans.select do |span|
      span["source"] == source && span["text"].length <= max_chars &&
        Rag::TurnPerception.literal_fragment?(text, span["text"])
    end
    candidates.min_by { |span| span["text"].length }&.fetch("index")
  end

  def recorded_span_index(spans, text, turn:, fixture:, field:, max_chars: Rag::ActiveEpisode::MAX_OBSERVATION_CHARS)
    unless Rag::TurnPerception.literal_fragment?(text, turn)
      counts[:parity] += 1
      return
    end

    index = span_index(spans, text, max_chars: max_chars)
    return index if index

    counts[:missing_span] += 1
    # A test assertion crosses the interpreter's StandardError recovery.
    raise Minitest::Assertion, "No numbered technician span for #{field} #{text.inspect} in #{fixture}. Message: #{turn.inspect}"
  end
end
