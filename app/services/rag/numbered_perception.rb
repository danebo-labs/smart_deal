# frozen_string_literal: true

module Rag
  # Validates each field independently before handing accepted evidence to the
  # existing perception and answer contract.
  class NumberedPerception
    attr_reader :errors, :payload, :replies, :diagnosis

    def initialize(raw, spans:, episode:)
      @spans = spans
      @episode = episode
      @errors = []
      @properties = TurnPerception.tool_schema(contextual: true).fetch(:properties).stringify_keys
      @raw = raw.is_a?(Hash) ? raw.deep_stringify_keys : {}
      (@raw.keys - @properties.keys).each { |key| reject(key, "not_in_schema") }
      @replies = read_replies
      @diagnosis = read_diagnosis
      target = read_target
      move = read_move
      move = "report" if move == "unclear" && target.nil?
      @payload = {
        "move" => move,
        "assertions" => read_list("identities"),
        "observations" => read_list("observations"),
        "pending_resolution" => nil,
        "clarification_target" => target,
        "new_work_evidence" => read_field("new_work_evidence"),
        "checks" => read_list("checks"),
        "part_replies" => []
      }
    end

    # DiagnosticReview still consumes the previous shape. Its output stays
    # separate from the indexed tool contract.
    def review_input
      payload.merge(
        "diagnosis" => diagnosis&.to_trace,
        "part_replies" => replies.map { |reply| reply.except("indexed_spans") }
      )
    end

    def preserve_symptom(previous)
      invalid = errors.any? { |entry| entry["field"].start_with?("symptom") }
      previously_valid = previous.errors.none? { |entry| entry["field"].start_with?("symptom") }
      return unless invalid && previously_valid && previous.diagnosis

      prior = previous.diagnosis
      @diagnosis = DiagnosticTurn.new(prior.status, prior.symptom, prior.test, diagnosis&.search || prior.search, indexed: true)
    end

    def record_rejections(perception)
      perception.field_rejections.each do |entry|
        field = entry["field"].to_s.sub(/\Aassertions/, "identities")
        reject(field, entry["reason"])
      end
      self
    end

    private

    def read_move
      move = read_field("move") || "report"
      if move == "answer_pending" && replies.empty?
        reject("move", "answer_pending_without_reply")
        return "report"
      end

      move
    end

    def read_target
      target = read_field("clarification_target")
      error = TurnPerception.clarification_failure({ "move" => @raw["move"], "clarification_target" => target })
      return target unless error

      reject("clarification_target", error)
      nil
    end

    def read_diagnosis
      search = read_list("search").map(&:squish).reject(&:empty?).join(" ").first(DiagnosticTurn::MAX_OBJECTIVE).presence
      raw = @raw["symptom"]
      unless shape?(raw, @properties.fetch("symptom"))
        reject("symptom", "invalid_shape")
        return DiagnosticTurn.new("undetermined", nil, nil, nil, search, indexed: true) if search
        return
      end

      status = raw["status"]
      symptom = technician_span(raw["symptom_span"], "symptom.symptom_span")
      test = technician_span(raw["test_span"], "symptom.test_span")
      case status
      when "cleared_in_test"
        if !symptom || !test || symptom == test || symptom.text == test.text
          reject("symptom", "distinct_technician_spans_required")
          status = "undetermined"
        end
      when "persists"
        unless symptom
          reject("symptom", "symptom_span_required")
          status = "undetermined"
        end
      when "undetermined"
        reject("symptom", "undetermined_with_evidence") if symptom || test
      end

      DiagnosticTurn.new(status, (symptom&.text unless status == "undetermined"),
        (test&.text unless status == "undetermined"), nil, search, indexed: true)
    end

    def technician_span(index, field)
      return if index == -1

      span = @spans[index]
      return span if span&.source == "technician"

      reject(field, "invalid_technician_span")
    end

    def read_replies
      parts = AnswerContract.open_parts(@episode).index_by { |part| part["id"] }
      seen = Set.new
      read_list("replies").filter_map.with_index do |row, index|
        field = "replies[#{index}]"
        part = parts[row["part_id"]]
        next reject(field, "unknown_part") unless part
        next reject(field, "repeated_part") if seen.include?(row["part_id"])

        evidence = row["spans"].map { |id| @spans[id] }
        if row["state"] == "unanswered"
          reject(field, "unanswered_with_evidence") if evidence.any?
          next
        end
        next reject(field, "invalid_span") if evidence.empty? || evidence.any?(&:nil?)

        reason = AnswerContract.indexed_evidence_failure(part, row["state"], evidence)
        next reject(field, reason) if reason

        seen.add(row["part_id"])
        first = evidence.find { |span| span.source == "technician" } || evidence.first
        {
          "question_id" => @episode.pending_question.fetch("id"),
          "part_id" => row["part_id"], "state" => row["state"],
          "quote" => first.text, "indexed_spans" => evidence.uniq,
          "source" => ("photo" if first.source == "photo"),
          "missing" => row["missing"].join(", ").first(TurnPerception::MAX_MISSING_CHARS).presence
        }.compact
      end
    end

    def read_field(field)
      return @raw[field] if @raw.key?(field) && shape?(@raw[field], @properties.fetch(field))

      reject(field, "invalid_shape")
    end

    def read_list(field)
      value = @raw[field]
      unless value.is_a?(Array)
        reject(field, "invalid_shape")
        return []
      end

      schema = @properties.fetch(field)
      limit = schema.fetch(:maxItems)
      reject(field, "too_many_items") if value.size > limit
      value.first(limit).filter_map.with_index do |item, index|
        shape?(item, schema.fetch(:items)) ? item : reject("#{field}[#{index}]", "invalid_shape")
      end
    end

    def shape?(value, schema)
      return false if schema[:enum] && schema[:enum].exclude?(value)

      Array(schema[:type]).any? do |type|
        case type
        when "null" then value.nil?
        when "integer" then value.is_a?(Integer)
        when "string" then value.is_a?(String) && (!schema[:maxLength] || value.length <= schema[:maxLength])
        when "array"
          value.is_a?(Array) && value.size <= schema.fetch(:maxItems) &&
            value.all? { |item| shape?(item, schema.fetch(:items)) }
        when "object"
          next false unless value.is_a?(Hash)

          properties = schema.fetch(:properties).stringify_keys
          (value.keys - properties.keys).empty? && (schema.fetch(:required) - value.keys).empty? &&
            value.all? { |key, item| shape?(item, properties.fetch(key)) }
        end
      end
    end

    def reject(field, reason)
      @errors << { "field" => field, "reason" => reason }
      nil
    end
  end
end
