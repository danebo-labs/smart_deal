# frozen_string_literal: true

module Rag
  # Validates each field independently before handing accepted evidence to the
  # existing perception and answer contract.
  class NumberedPerception
    attr_reader :errors, :field_drops, :payload, :replies, :diagnosis

    def initialize(raw, spans:, episode:)
      @spans = spans
      @episode = episode
      @errors = []
      @field_drops = []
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
        "observations" => read_observations,
        "pending_resolution" => nil,
        "clarification_target" => target,
        "new_work_evidence" => read_field("new_work_evidence"),
        "checks" => read_checks,
        "part_replies" => []
      }
    end

    def preserve_symptom(previous)
      invalid = errors.any? { |entry| entry["field"].start_with?("symptom") }
      previously_valid = previous.errors.none? { |entry| entry["field"].start_with?("symptom") }
      return unless invalid && previously_valid && previous.diagnosis

      prior = previous.diagnosis
      @diagnosis = DiagnosticTurn.new(prior.status, prior.symptom, prior.test, diagnosis&.search || prior.search, indexed: true)
    end

    def record_rejections(perception)
      @field_drops = perception.field_rejections.map do |entry|
        entry.merge("field" => entry.fetch("field").sub(/\Aassertions/, "identities"))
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
      symptom = technician_span(raw["symptom_span"], "symptom.symptom_span") unless raw["symptom_span"] == -1
      test = technician_span(raw["test_span"], "symptom.test_span") unless raw["test_span"] == -1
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

    def technician_span(index, field, max_chars: nil)
      span = @spans[index]
      return reject(field, "invalid_technician_span") unless span&.source == "technician"
      return reject(field, "span_over_length") if max_chars && span.text.length > max_chars

      span
    end

    def read_observations
      read_list("observations") do |id, index|
        technician_span(id, "observations[#{index}]")&.text
      end
    end

    def read_checks
      schema = @properties.fetch("checks").fetch(:items)
      read_list("checks", validate_items: false) do |row, index|
        field = "checks[#{index}]"
        next reject(field, "invalid_shape") unless row.is_a?(Hash) && shape?(row.merge("result_span" => -1), schema)

        subject = technician_span(row["span"], "#{field}.span", max_chars: ActiveEpisode::MAX_CHECK_CHARS)
        result_id = row["result_span"]
        result = if !result_id.is_a?(Integer)
          reject("#{field}.result_span", "invalid_shape")
        elsif result_id != -1
          technician_span(result_id, "#{field}.result_span", max_chars: ActiveEpisode::MAX_CHECK_CHARS)
        end
        next unless subject

        { "subject" => subject.text, "status" => row["status"], "result" => result&.text }
      end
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

    def read_list(field, validate_items: true)
      value = @raw[field]
      unless value.is_a?(Array)
        reject(field, "invalid_shape")
        return []
      end

      schema = @properties.fetch(field)
      limit = schema.fetch(:maxItems)
      reject(field, "too_many_items") if value.size > limit
      value.first(limit).filter_map.with_index do |item, index|
        next reject("#{field}[#{index}]", "invalid_shape") if validate_items && !shape?(item, schema.fetch(:items))

        block_given? ? yield(item, index) : item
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
