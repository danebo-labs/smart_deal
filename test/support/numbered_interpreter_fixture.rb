# frozen_string_literal: true

# Translates old recorded classifier payloads for doubles that now receive the
# numbered schema. The application never reads the old shape on this route.
module NumberedInterpreterFixture
  module_function

  def adapt(tool, request)
    context = request["work_context"]
    return tool unless tool.is_a?(Hash) && context&.key?("spans") && tool.key?("assertions")

    spans = context.fetch("spans")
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
    {
      "move" => move, "identities" => tool.fetch("assertions"), "observations" => tool.fetch("observations"),
      "clarification_target" => tool["clarification_target"], "new_work_evidence" => tool["new_work_evidence"],
      "checks" => Array(tool["checks"]), "replies" => replies, "symptom" => symptom,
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

  def span_index(spans, text, source = "technician")
    return if text.blank?

    candidates = spans.select { |span| span["source"] == source }
    exact = candidates.find { |span| span["text"] == text }
    folded = Rag::TurnPerception.orthographic_fold(Rag::TurnPerception.normalize_span_text(text))
    best = candidates.select do |span|
      Rag::TurnPerception.orthographic_fold(Rag::TurnPerception.normalize_span_text(span["text"])).include?(folded)
    end.min_by { |span| span["text"].length }
    (exact || best)&.fetch("index")
  end
end
