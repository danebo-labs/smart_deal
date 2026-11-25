# frozen_string_literal: true

module Rag
  # Audits a turn against its reloaded state and the evidence captured while
  # interpreting and publishing it. The runner uses the same audit for text and photo.
  class CheckOutcomeAudit
    def initialize(opened:, summary:, events:, message:, photo_text:, sequence:)
      @opened = opened
      @summary = summary
      @events = events
      @cid = summary.fetch("correlation_id")
      @texts = { "technician" => message, "photo" => photo_text }
      @sequence = sequence
      @replies = Array(summary["replies"])
      current = @replies.select { |row| row["cid"] == @cid }
      @deferrals, @answers = current.partition { |row| row["state"] == "deferred" }
      @decision = event("companion_followup") { |row| row.key?("action") }
      @required = event("check_outcome")&.fetch("required", nil) || (@opened ? AnswerContract.required_checks(@opened) : [])
    end

    def call
      allowed_deferrals = @deferrals.select { |row| supported_deferral?(row) }
      {
        "I1" => @summary["asked_again"] == @summary.dig("pending", "question"),
        "I2" => interpreter_replies?,
        "I3" => subjects_match?,
        "I4" => supported_switch?(allowed_deferrals) && allowed_deferrals == @deferrals,
        "I5" => @deferrals.all? { |row| original_check(row)&.fetch("purpose", nil) == "diagnostic" },
        "I6" => valid_closure?,
        "I7" => unique_deferrals?,
        "I8" => @sequence.present? && @summary.dig("outcome", "turn") == @sequence
      }
    end

    private

    def event(kind)
      @events.reverse.find do |row|
        row["kind"] == kind && row["correlation_id"].to_s == @cid && (!block_given? || yield(row))
      end
    end

    def interpreter_replies?
      stored = Array(event("answer_report") { |row| row["stage"] == "memory" }&.dig("stored"))
      @answers.all? do |row|
        stored.include?(row["id"]) && fragments(row).present?
      end
    end

    def fragments(row)
      spans = row["sp"] || [ [ row["src"] || "technician", row["a"], row["b"] ] ]
      return if spans.blank?

      texts = spans.map { |source, first, last| fragment(source, first, last) }
      texts if texts.all?(&:present?)
    end

    def fragment(source, first, last)
      body = @texts[source]
      return unless body && first.is_a?(Integer) && last.is_a?(Integer) && first >= 0 && last > first && last <= body.length

      body[first...last]
    end

    def subjects_match?
      question = @opened&.pending_question
      @answers.all? do |row|
        part = Array(question&.dig("parts")).find { |item| item["id"] == row["p"] && question["id"] == row["q"] }
        evidence = fragments(row)
        part && evidence && !AnswerContract.subject_mismatch?(part["text"], evidence)
      end
    end

    def supported_switch?(deferrals)
      old = @opened&.pending_question
      old_id = old&.dig("id")
      pending = @summary["pending"]
      return true if old_id.blank? || old.values_at("id", "question") == pending&.values_at("id", "question")

      @required.select { |row| row["question_id"] == old_id }.all? do |check|
        deferrals.any? { |row| row.values_at("q", "p") == check.values_at("question_id", "part_id") }
      end
    end

    def original_check(row)
      @required.find { |check| check.values_at("question_id", "part_id") == row.values_at("q", "p") }
    end

    def supported_deferral?(row)
      why = row["why"]
      check = original_check(row)
      return false unless check && why.present? && why.length <= PendingQuestion::MAX_WHY_CHARS

      if row["src"] == "status"
        why == AnswerContract::CLEARED_STATUS
      elsif row["src"] == "manual"
        numbers = why.scan(FollowupQuestion::CITATION).flatten.map(&:to_i)
        Array(@decision&.dig("deferral_sources")).any? do |source|
          same_document = row.values_at("doc", "page") == source.values_at("doc", "page")
          same_document && (numbers.empty? ? CheckOutcomeFlag.enabled? : numbers.include?(source["number"]))
        end
      elsif row["src"].in?(%w[technician photo])
        literal = fragment(*row.values_at("src", "a", "b"))
        quotes = why.scan(/«([^»]+)»|“([^”]+)”/).flatten.compact
        quotes = [ why ] if quotes.empty?
        cited = literal.present? && quotes.include?(literal)
        indexed = CheckOutcomeFlag.enabled? && literal.present?
        (cited || indexed) && (row["src"] != "photo" || row["photo_cid"] == @cid)
      else
        false
      end
    end

    def valid_closure?
      return true unless @decision&.dig("action") == "close"

      diagnosis = event("diagnostic_turn")
      reported = diagnosis&.values_at("symptom", "test")
      cleared = Array(@summary.dig("outcome", "required")).empty? &&
        @summary["pending"].nil? && @summary["asked_again"].nil? &&
        diagnosis&.dig("status") == "cleared_in_test" && reported.all?(&:present?) &&
        reported.uniq.size == 2 && reported.all? { |text| @texts.fetch("technician").to_s.include?(text) }
      return false unless cleared
      return false if @required.any? { |check| check["purpose"] == "safety" }
      return true if @required.empty?

      @required.all? do |check|
        check["purpose"] == "diagnostic" && @replies.any? do |row|
          row["state"] == "deferred" && row["src"] == "status" && row["why"] == AnswerContract::CLEARED_STATUS &&
            row.values_at("q", "p") == check.values_at("question_id", "part_id")
        end
      end
    end

    def unique_deferrals?
      before = Array(@opened&.replies).select { |row| row["state"] == "deferred" }.pluck("p")
      all = @replies.select { |row| row["state"] == "deferred" }.pluck("p")
      all.uniq == all && (@deferrals.pluck("p") & before).empty?
    end
  end
end
