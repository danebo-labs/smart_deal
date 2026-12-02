# frozen_string_literal: true

module Rag
  # Designators the technician stated for this case (or a photo showed): the
  # model, controller, fault code and literal identifiers. They are added to
  # the text turn's retrieval query when the interpreter's search left them
  # out, so a later turn about a reading still retrieves the row of the code
  # and board already reported. Catalog guesses are not anchors.
  class CaseRetrievalAnchors
    FACT_KEYS = %w[model controller fault_code].freeze
    SOURCES = %w[user photo].freeze

    def self.call(episode, search:, limit:)
      new(episode).call(search: search, limit: limit)
    end

    def initialize(episode)
      @episode = episode
    end

    def call(search:, limit:)
      present = FollowupQueryRewriter.normalize_label(search)
      room = limit - search.to_s.length
      candidates.each_with_object([]) do |value, kept|
        label = FollowupQueryRewriter.normalize_label(value)
        next if label.blank? || contains?(present, label)
        break kept if value.length + 1 > room

        kept << value
        present = "#{present} #{label}"
        room -= value.length + 1
      end
    end

    private

    def candidates
      facts = FACT_KEYS.filter_map do |key|
        fact = @episode.fact(key)
        fact["value"].to_s.squish.presence if fact&.dig("status") == "known" && SOURCES.include?(fact["source"].to_s)
      end
      identifiers = Array(@episode.identifiers).filter_map do |item|
        item["value"].to_s.squish.presence if item.is_a?(Hash) && SOURCES.include?(item["source"].to_s)
      end
      (facts + identifiers).uniq
    end

    def contains?(haystack, label)
      " #{haystack} ".include?(" #{label} ")
    end
  end
end
