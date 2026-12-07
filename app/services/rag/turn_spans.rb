# frozen_string_literal: true

module Rag
  # Character offsets into the admitted message or the correlated photo reading.
  class TurnSpans
    SENTENCE = /(?<=[.!?])\s+|\n+/
    CLAUSE = /(?<=[;:,])\s+|\s+(?:y|e|o|ni|pero|aunque)\s+/i
    MAX_TECHNICIAN_SPANS = 48
    MAX_PHOTO_SPAN_CHARS = 180

    Span = Data.define(:source, :text, :start, :finish)
    attr_reader :sentences
    # Numbering drops this tail from a phrase. Two spans that open on the same
    # character and differ only by it are one fragment of the technician's message.
    TRAILING_DELIMITER = ".!?;:,"

    def self.same_numbered_fragment?(left, right, turn)
      return false unless left.respond_to?(:start) && right.respond_to?(:start) && left.start == right.start

      shorter, longer = [ left.finish, right.finish ].minmax
      turn.to_s[shorter...longer].to_s.each_char.all? { |char| TRAILING_DELIMITER.include?(char) }
    end

    # "A32 . 4" is one dictated code. The sentence split sees the dot and the
    # following space and would keep only "A32". A dot between digits stays
    # inside the same fragment, with the technician's spaces.
    def self.join_dotted_codes(sentences, turn)
      sentences.each_with_object([]) do |span, merged|
        previous = merged.last
        if previous && dotted_continuation?(previous, span)
          merged[-1] = Span.new(previous.source, turn[previous.start...span.finish], previous.start, span.finish)
        else
          merged << span
        end
      end
    end

    def self.dotted_continuation?(left, right)
      body = strip_trailing_space(left.text)
      return false unless body.end_with?(".")

      core = strip_trailing_space(body[0...-1].to_s)
      digit?(core[-1]) && digit?(right.text[0])
    end

    def self.strip_trailing_space(text)
      text = text.to_s.dup
      text.chop! while text.end_with?(" ")
      text
    end

    def self.digit?(char)
      !char.nil? && char >= "0" && char <= "9"
    end

    def self.fragments(text, separator, source:, offset: 0)
      cursor = 0
      text.split(separator).filter_map do |piece|
        start = text.index(piece, cursor)
        cursor = start + piece.length
        literal = piece.strip
        next if literal.empty?

        start += piece.index(literal) + offset
        Span.new(source, literal, start, start + literal.length)
      end
    end

    def initialize(turn, photo_context: nil)
      sentences = self.class.join_dotted_codes(self.class.fragments(turn, SENTENCE, source: "technician"), turn)
      @sentences = sentences
      clauses = sentences.flat_map do |sentence|
        self.class.fragments(sentence.text, CLAUSE, source: sentence.source, offset: sentence.start)
      end
      pairs = clauses.each_cons(2).filter_map do |left, right|
        text = turn[left.start...right.finish]
        next if text.length > ActiveEpisode::MAX_OBSERVATION_CHARS

        Span.new(left.source, text, left.start, right.finish)
      end
      phrases = [ *clauses, *pairs ].map do |span|
        text = span.text.sub(/[.!?;:,]+\z/, "").rstrip
        span.with(text: text, finish: span.start + text.length)
      end
      technician = [ *sentences, *clauses, *pairs, *phrases ].uniq
        .select { |span| span.text.length.between?(1, ActiveEpisode::MAX_OBSERVATION_CHARS) }.first(MAX_TECHNICIAN_SPANS)
      @spans = technician + Array(photo_context&.reply_spans)
    end

    def [](index)
      @spans[index] if index.is_a?(Integer) && index >= 0
    end

    def to_prompt
      @spans.each_with_index.map do |span, index|
        { "index" => index, "source" => span.source, "text" => span.text }
      end
    end
  end
end
