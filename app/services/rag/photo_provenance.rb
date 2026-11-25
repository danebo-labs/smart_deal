# frozen_string_literal: true

module Rag
  # The marker is a declaration from the generator. The accepted reading
  # supplies the only literals that can support it.
  class PhotoProvenance
    MARKER = /[ \t]*\[F\]/
    PRINTED_NUMBER = /[+−-]?#{CompanionCitedFloor::NUMBER}/
    TRAILING_MARKERS = /\A(?:[ \t]*\[(?:\d+|F)\])+/

    def self.episode_for(session, episode = nil)
      return unless CheckOutcomeFlag.enabled? && session.is_a?(FieldCases::TurnContext)

      materialized = SessionContextBuilder.companion_episode(session, episode)
      materialized if AnswerContract.active?(materialized)
    end

    def self.active?(episode)
      CheckOutcomeFlag.enabled? && AnswerContract.active?(episode)
    end

    def self.marked?(text)
      MARKER.match?(text)
    end

    def self.trailing_markers(text)
      run = text[TRAILING_MARKERS]
      run if run && marked?(run)
    end

    def self.strip(text)
      text.to_s.gsub(MARKER, "")
    end

    def initialize(observation)
      @admitted = observation.present?
      @literals = [ *Array(observation&.dig("visible_text")), observation&.dig("observed_summary") ]
        .compact_blank.map { |text| normalize(text) }
      @numbers = @literals.flat_map { |text| text.scan(PRINTED_NUMBER) }
    end

    def rejection(sentence)
      return "no_admitted_observation" unless @admitted
      return "unverified_quote" if unverified_quote?(sentence)

      "unverified_number" if (sentence.scan(PRINTED_NUMBER) - @numbers).any?
    end

    def unverified_quote?(sentence)
      sentence.scan(CompanionTurnPublication::QUOTE_PATTERN).any? do |guillemet, _curly, _straight|
        guillemet.present? && !backs_quote?(guillemet)
      end
    end

    def backs_quote?(quote)
      literal = normalize(quote)
      @literals.any? { |text| text.include?(literal) }
    end

    private

    def normalize(text)
      text.unicode_normalize(:nfd).delete("\u0300-\u036f").downcase.squish
    end
  end
end
