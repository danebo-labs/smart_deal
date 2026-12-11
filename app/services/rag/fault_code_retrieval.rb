# frozen_string_literal: true

module Rag
  # Retrieval layer: the search for a turn about the reported fault code.
  #
  # The interpreter decides whether the turn is about the code: it reports
  # the code in this turn (stored with this turn's correlation id), or it
  # sets code_focus, for example when the technician names the equipment of
  # a code already reported or says what that label is. This class only
  # composes the query from the case state: the equipment the technician
  # named, "error", the code, and what the technician observed when
  # reporting it. Fault listings index a code row under its equipment and
  # the code itself, often in another language ("Fault 102", "Err48");
  # words outside that row ("variador", "código de falla") push the row out
  # of the results, so they stay out.
  class FaultCodeRetrieval
    SOURCES = CaseRetrievalAnchors::SOURCES
    IDENTITY_KEYS = %w[manufacturer model controller].freeze
    # code, equipment and observations are the case state the query came
    # from; FaultCodePageLocator reads them to choose the code's pages.
    Result = Data.define(:query, :trigger, :code, :equipment, :observations) do
      def to_trace
        { "query" => query, "trigger" => trigger }
      end
    end

    def self.call(episode, correlation_id:, limit:, focus: false)
      new(episode, correlation_id.to_s, focus).call(limit)
    end

    def initialize(episode, correlation_id, focus)
      @episode = episode
      @correlation_id = correlation_id
      @focus = focus == true
    end

    def call(limit)
      code = stated(@episode&.fact("fault_code"))
      return unless code && @correlation_id.present?

      trigger = if reported_this_turn? then "code_reported_this_turn"
      elsif @focus then "interpreter_code_focus"
      end
      return unless trigger

      code_label = label(code)
      parts = designators.reject { |value| contains?(value, code_label) || contains?(code, label(value)) }
      parts += [ "error", code ]
      parts += observations.reject { |text| contains?(text, code_label) }
      Result.new(query: fit(distinct_words(parts), limit), trigger: trigger, code: code,
        equipment: designators.uniq, observations: observations)
    end

    private

    def stated(fact)
      fact["value"].to_s.squish.presence if fact&.dig("status") == "known" && SOURCES.include?(fact["source"].to_s)
    end

    def reported_this_turn?
      @episode.fact("fault_code")["correlation_id"].to_s == @correlation_id
    end

    def user_identifiers
      Array(@episode.identifiers).select do |item|
        item.is_a?(Hash) && SOURCES.include?(item["source"].to_s) && item["value"].to_s.squish.present?
      end
    end

    def designators
      IDENTITY_KEYS.filter_map { |key| stated(@episode.fact(key)) } + user_identifiers.map { |item| item["value"].to_s.squish }
    end

    # Only the technician's words from the turn that reported the code.
    def observations
      reported = @episode.fact("fault_code")["correlation_id"].to_s
      Array(@episode.observations).filter_map do |item|
        item["text"].to_s.squish.presence if item.is_a?(Hash) && item["correlation_id"].to_s == reported
      end
    end

    # Each word once, in order: "error" from the composition and from a
    # stored "error 48" collapse, as does a designator the model repeats.
    def distinct_words(parts)
      seen = []
      parts.join(" ").split.select do |word|
        key = label(word)
        next true if key.empty?
        next false if seen.include?(key)

        seen << key
      end
    end

    def label(text)
      FollowupQueryRewriter.normalize_label(text)
    end

    def contains?(text, wanted)
      wanted.present? && " #{label(text)} ".include?(" #{wanted} ")
    end

    def fit(words, limit)
      words.each_with_object([]) do |word, kept|
        break kept if (kept + [ word ]).join(" ").length > limit

        kept << word
      end.join(" ")
    end
  end
end
