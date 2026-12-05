# frozen_string_literal: true

module Rag
  # A proposed identity can match text without naming the whole label. Keep
  # offsets into the original turn so typography never changes the evidence.
  class IdentityEvidence
    JOINERS = [ ".", ",", "-", "/" ].freeze
    LABEL_CHARACTERS = [ "+", "_" ].freeze
    Match = Data.define(:start, :finish, :whole) do
      def within?(span)
        span.start <= start && finish <= span.finish
      end
    end

    def initialize(text)
      @text = text
      @folded, @offsets = folded_with_offsets(text)
    end

    def matches(proposal)
      candidate, = folded_with_offsets(proposal)
      candidate = candidate.strip
      return [] if candidate.empty?

      TurnPerception.quote_indexes(@folded, candidate).map do |start|
        finish = start + candidate.length
        left = start.positive? && continues_label?(start - 1, -1)
        right = continues_label?(finish, 1)
        Match.new(@offsets.fetch(start), @offsets[finish] || @text.length, !left && !right)
      end
    end

    private

    def folded_with_offsets(text)
      folded, offsets = TurnPerception.folded_index(text)
      collapsed = +""
      positions = []
      folded.each_char.with_index do |char, index|
        char = " " if char.blank?
        next if char == " " && collapsed.end_with?(" ")

        collapsed << char
        positions << offsets.fetch(index)
      end
      [ collapsed, positions ]
    end

    def continues_label?(index, direction)
      char = @folded[index]
      return true if label_character?(char)
      return false unless JOINERS.include?(char)

      neighbor = index + direction
      neighbor >= 0 && label_character?(@folded[neighbor])
    end

    def label_character?(char)
      char && (char.upcase != char.downcase || ("0".."9").cover?(char) || LABEL_CHARACTERS.include?(char))
    end
  end
end
