# frozen_string_literal: true

module Rag
  module DiagnosticClosureText
    FINDING = /\A(\s*(?:[-*•]\s+)?(?:\*\*)?(?:hallazgo|finding)(?:\s+\([^)]+\))?:(?:\*\*)?\s*)(.+)/i
    CURRENT = /\A(?:hoy|actualmente|ahora|today|currently|now)\b/i
    # A completed trial cannot also be the thing that failed to appear.
    # Keep the preceding reported result without guessing the missing noun.
    MISSING_SUBJECT = /
      \s+(?:y|pero)\s+no\s+(?:apareci[oó]|reapareci[oó]|se\s+registr[oó])\s+
      ningun[oa]\s+de\s+l[oa]s\s+(?:(?:dos|tres|cuatro|\d+)\s+)?
      (?:viajes|maniobras|ciclos|pruebas|intentos)\b(?=\s*[.!?;]|\s*\z)
    /ix

    module_function

    def call(text, turn:)
      text.lines.filter_map do |line|
        next line if line.match?(CompanionTurnPublication::CITATION_PATTERN)

        if (heading = FINDING.match(line))
          sentences = heading[2].split(PendingQuestion::SENTENCE_BREAK)
          sentences.reject! { |sentence| sentence.match?(CURRENT) && !ObservationText.covered_by?(turn, sentence) }
          next if sentences.empty?

          line = "#{heading[1]}#{sentences.join(' ')}#{line.end_with?("\n") ? "\n" : ""}"
        end
        symptom_fragment(line)
      end.join
    end

    def symptom_fragment(text)
      text&.gsub(MISSING_SUBJECT, "")
    end
  end
end
