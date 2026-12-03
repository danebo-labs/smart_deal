# frozen_string_literal: true

module Rag
  # Connects a deferred test and its stored results to the reply that
  # establishes when the correction happened.
  class PriorDiagnosticTest
    RELATIONS = %w[after before unknown].freeze
    MAX_UNVERIFIED = 3
    Result = Data.define(:reply_id, :part_id, :relation, :results, :unverified) do
      def to_trace
        { "reply_id" => reply_id, "part_id" => part_id, "relation" => relation }
      end
    end

    def self.schema
      TurnPerception.indexed_object(
        reply_id: { type: "string" },
        relation: { type: "string", enum: RELATIONS },
        checks: { type: "array", maxItems: ActiveEpisode::MAX_CHECKS, items: { type: "integer" } },
        unverified: { type: "array", maxItems: MAX_UNVERIFIED, items: { type: "integer" } }
      )
    end

    def self.candidate(episode)
      question = episode&.pending_question
      return unless question&.dig("purpose") == "diagnostic"

      active = Array(question["parts"]).reject { |part| part["role"] == "declared" }
      return unless active.one? && question["asked_cid"].present?

      candidates = episode.replies.select do |row|
        next false unless row.values_at("purpose", "state", "src") == %w[diagnostic deferred technician]

        if question["test_reply"]
          row["id"] == question["test_reply"]
        else
          row["cid"] == question["asked_cid"]
        end
      end
      return unless candidates.one?

      reply = candidates.first
      checks = episode.checks.each_with_index.filter_map do |row, index|
        next unless row["correlation_id"] == reply["cid"] && row["status"] == "done" && row["result"].present?

        { "index" => index, "subject" => row["subject"], "result" => row["result"] }
      end
      return if checks.empty?

      { "reply_id" => reply["id"], "part_id" => active.first.fetch("id"), "checks" => checks }
    end

    def self.bind(episode, raw, replies)
      candidate = candidate(episode)
      return unless candidate && raw["reply_id"] == candidate["reply_id"]

      part = candidate.fetch("part_id")
      relation = raw.fetch("relation")
      state = relation == "unknown" ? "partial" : "complete"
      return unless replies.any? { |row| row.values_at("part_id", "state") == [ part, state ] && !row["source"] }

      checks = candidate.fetch("checks").index_by { |row| row.fetch("index") }
      results = raw.fetch("checks").uniq.map { |index| checks[index]&.fetch("result") }
      return unless results.present? && results.all?

      reply = episode.replies.find { |row| row["id"] == candidate["reply_id"] }
      # Only observations already on the episode at the time of the test
      # can be supplied as earlier corroboration.
      boundary = episode.observations.rindex { |row| row["correlation_id"] == reply["cid"] }
      unverified = raw.fetch("unverified").uniq.filter_map do |index|
        episode.observations[index]["text"] if relation == "after" && boundary && index.between?(0, boundary)
      end
      Result.new(reply["id"], part, relation, results.uniq, unverified)
    end
  end
end
