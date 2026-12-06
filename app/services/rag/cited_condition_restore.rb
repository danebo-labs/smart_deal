# frozen_string_literal: true

module Rag
  # The citation guard drops a paraphrase. When that sentence cited a source,
  # the source's own conditional sentence can still be quoted. The paraphrase
  # is not put back. A quote that the same citation check rejects is not used.
  class CitedConditionRestore
    CONDITION = /en caso de|si |cuando /i
    PARAMETER = /[A-Z]{2,}(?:-[A-Z0-9]+)+/

    def self.call(text:, sources:, removed:)
      new(text: text, sources: sources, removed: removed).call
    end

    def initialize(text:, sources:, removed:)
      @text = text.to_s.strip
      @sources = Array(sources)
      @removed = Array(removed)
    end

    def call
      return nil if @text.blank? || @text.match?(CompanionTurnPublication::CITATION_PATTERN)

      sentence, number = quoted_sentence
      return nil unless sentence && number

      "#{@text}\n\n«#{sentence}» [#{number}]"
    end

    private

    def quoted_sentence
      @removed.each do |item|
        body = item.is_a?(Hash) ? item["sentence"].to_s : ""
        number = body.scan(CompanionTurnPublication::CITATION_PATTERN).flatten.map(&:to_i).find(&:positive?)
        next unless number

        source = @sources[number - 1]
        next unless source && CompanionTurnPublication.citable_source?(source)

        content = CompanionTurnPublication.content_of(source)
        # A sentence that already states its own condition was not dropped for
        # lack of one. A shared parameter is not enough: the removed sentence
        # has to use the line's own wording.
        line = matching_line(content, needles(body)) unless body.match?(CONDITION)
        line = nil if line.present? && !shares_wording?(body, line)
        if line.present?
          next unless CompanionTurnPublication.verified_quote(line, [ source ])
        else
          line = governing_sentence(content, body, source)
          next if line.blank?
        end

        return [ line, number ]
      end
      nil
    end

    def matching_line(content, needles)
      return if needles.empty?

      content.to_s.lines.map { |line| line.strip.sub(/\A[-*•]\s+/, "") }.select { |line|
        plain = line.gsub("**", "")
        plain.length > 40 && plain.match?(CONDITION) && needles.any? { |token| plain.include?(token) }
      }.max_by { |line| needles.count { |token| line.gsub("**", "").include?(token) } }
    end

    # The removed quote is a clause of a sentence that still carries its limit.
    # The published citation is that sentence, for whichever manual it came from.
    def governing_sentence(content, body, source)
      quotes = body.scan(CompanionTurnPublication::QUOTE_PATTERN).flatten.compact.map(&:strip).select { |quote|
        quote.split.size >= CompanionClaimBacking::MIN_BACKING_WORDS &&
          CompanionTurnPublication.verified_quote(quote, [ source ])&.dig(:condition_dropped)
      }
      return if quotes.empty?

      TurnSpans.fragments(content.to_s, TurnSpans::SENTENCE, source: "document").filter_map { |span|
        text = span.text.sub(/\A[-*•]\s+/, "")
        next unless quotes.any? { |quote| TurnPerception.locate(quote, text)["status"] == "located" }
        next unless quote_accepted?(text, source)

        text
      }.min_by(&:length)
    end

    def quote_accepted?(text, source)
      verdict = CompanionTurnPublication.verified_quote(text, [ source ])
      verdict && !verdict[:condition_dropped]
    end

    def needles(sentence)
      sentence.scan(PARAMETER).uniq
    end

    def shares_wording?(sentence, line)
      Rag::TurnSpans.fragments(sentence, Rag::TurnSpans::CLAUSE, source: "document").any? do |span|
        wording_located?(span.text, line) || wording_located?(span.text.split(" ", 2).last.to_s, line)
      end
    end

    def wording_located?(quote, line)
      text = quote.to_s.strip.sub(/[#{Regexp.escape(Rag::TurnSpans::TRAILING_DELIMITER)}]+\z/, "")
      return false if text.split.size < CompanionClaimBacking::MIN_BACKING_WORDS

      TurnPerception.locate(text, line.to_s.gsub("**", ""))["status"] == "located"
    end
  end
end
