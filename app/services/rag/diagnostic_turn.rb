# frozen_string_literal: true

module Rag
  # The interpreter's turn-local proposal. It can focus an existing Retrieve
  # and guide composition. It cannot authorize a source, a procedure or a write.
  class DiagnosticTurn
    STATES = %w[undetermined persists cleared_in_test].freeze
    MAX_OBJECTIVE = 120

    def self.schema
      {
        type: "object", additionalProperties: false, required: %w[status],
        properties: {
          status: { type: "string", enum: STATES },
          symptom: { type: "string", maxLength: ActiveEpisode::MAX_OBSERVATION_CHARS },
          test: { type: "string", maxLength: ActiveEpisode::MAX_OBSERVATION_CHARS },
          objective: { type: "string", maxLength: MAX_OBJECTIVE },
          search: { type: "string", maxLength: MAX_OBJECTIVE }
        }
      }
    end

    def self.parse(raw, turn:)
      return unless raw.is_a?(Hash) && (raw.keys - schema[:properties].keys.map(&:to_s)).empty?
      return unless STATES.include?(raw["status"])

      symptom = literal(raw["symptom"], turn)
      test = literal(raw["test"], turn)
      return if raw["status"] != "undetermined" && symptom.nil?
      return if raw["status"] == "cleared_in_test" && (test.nil? || test == symptom)

      new(raw["status"], symptom, test, bounded(raw["objective"]), bounded(raw["search"]))
    end

    def self.literal(text, turn)
      return unless text.is_a?(String) && text.present? && text.length <= ActiveEpisode::MAX_OBSERVATION_CHARS

      span = TurnPerception.locate(text, turn)
      turn[span["start"]...span["end"]] if span["status"] == "located"
    end

    def self.bounded(text)
      return unless text.is_a?(String) && text.length <= MAX_OBJECTIVE

      text.squish.presence
    end
    private_class_method :literal, :bounded

    attr_reader :status, :symptom, :test, :objective, :search, :prior_test, :verification_question, :verification_span, :trial_outcomes

    def initialize(status, symptom, test, objective, search, indexed: false, prior_test: nil, verification_question: nil, verification_span: nil, trial_outcomes: [], trial_complete: false, code_focus: false)
      @code_focus = code_focus == true
      @trial_complete = trial_complete
      @trial_outcomes = trial_outcomes
      @verification_question = verification_question
      @verification_span = verification_span
      @prior_test = prior_test
      @status = status
      @symptom = symptom
      @test = test
      @objective = objective
      @search = search if objective || indexed
    end

    def cleared_in_test?
      status == "cleared_in_test" && symptom.present? && test.present? &&
        (symptom != test || (@trial_complete && trial_outcomes.include?(symptom)))
    end

    # The interpreter judged this turn to be about the reported fault code
    # itself, so Retrieve looks for that code's row.
    def code_focus?
      @code_focus
    end

    def trial_complete?
      @trial_complete && cleared_in_test? && trial_outcomes.any? && verification_question.blank?
    end

    def to_trace
      { "status" => status, "symptom" => symptom, "test" => test, "objective" => objective, "search" => search,
        "prior_test" => prior_test&.to_trace, "code_focus" => (true if code_focus?) }.compact
    end

    def focus_query(text)
      return text unless search

      focused = [ text, search ].join("\n")
      focused.length <= FollowupQueryRewriter::MAX_COMPOSED_CHARS ? focused : text
    end
  end
end
