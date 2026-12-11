# frozen_string_literal: true

module FieldCases
  # Selects from the definitive answer and its episode. The saved speech
  # belongs to that turn, even if later turns change the case's checks.
  class SpokenAnswer
    MARKER = /\[(?:F|p\.?\s*\d+|\d+(?:\s*[,;–-][^\]\n]*)?)\]/i
    PAGE = /\s*\(?(?<!\p{L})(?:p{1,2}\.|págs?\.?|páginas?|pages?)\s*\d+(?:\s*[-–]\s*\d+)?\)?/i
    BULLET = /\A\s*(?:[-•*]|\d+[.)])\s+/
    HEADING = /\A\s*(?:\#{1,6}\s+.*|\*\*[^.!?¿*]+\*\*:?|[^.!?¿:]+:)\s*\z/
    MARKDOWN_HEADING = /\A\#{1,6}[ \t]+/
    FINDING_LABELS = %w[hallazgo finding].freeze
    RESULT_LABELS = [ "resultado", "resultado posterior", "result" ].freeze
    INTERVENTION_LABELS = %w[intervención intervention].freeze
    RECOMMENDATION_LABELS = [ "recomendación", "recommendation", "acción recomendada", "recommended action" ].freeze
    CHECK_LABELS = %w[comprobación check].freeze
    PRIORITY_LABELS = (RESULT_LABELS + RECOMMENDATION_LABELS).freeze
    UNVERIFIED_LABELS = [ "pendiente", "pendientes", "sin verificar", "unverified" ].freeze
    UNVERIFIED_STATEMENT = /\b(?:qued(?:a|an|ó|aron)\s+(?:pendientes?|sin\s+verificar)|sigu(?:e|en)\s+sin\s+verificar|remain(?:s)?\s+unverified)\b/i
    PLAIN_LABELS = (FINDING_LABELS + PRIORITY_LABELS + UNVERIFIED_LABELS +
      %w[manual foto photo intervención intervention comprobación check lectura reading alcance scope]).freeze
    LABEL_QUALIFIER = /[ \t]+\([^()\r\n:]+\)/
    LABEL = /\A\s*(?:\*\*([^*:]+)(?::\*\*|\*\*:)|(#{PLAIN_LABELS.join('|')})(?:#{LABEL_QUALIFIER})?:)[ \t]*/i
    RECOMMENDATION = /\b(?:
      recomiendo | mi\s+recomendación\s+es | el\s+manual\s+recomienda | the\s+manual\s+recommends |
      la\s+(?:corrección|acción|opción)\s+(?:compatible|recomendada|indicada|que\s+encaja)
        (?:\s+(?:con|para)\s+[^.!?;:]+)?\s+(?:es|sería) |
      I\s+recommend | my\s+recommendation\s+is |
      the\s+(?:recommended|appropriate)\s+(?:action|correction)(?:\s+for\s+[^.!?;:]+)?\s+is
    )\b/ix
    NEGATED_RECOMMENDATION = /\b(?:no(?:\s+(?:lo|la|los|las))?\s+recomiend\w*|
      (?:do\s+not|don['’]t|would\s+not|wouldn['’]t)\s+recommend)\b/ix
    UNNAMED_REJECTION = /\b(?:no\s+(?:lo|la|los|las)\s+recomiend\w*|
      (?:do\s+not|don['’]t|would\s+not|wouldn['’]t)\s+recommend\s+(?:it|that|this))\s*(?:aqu[ií]|here)?[.!…]?\z/ix
    QUESTION = /[¿?？]/
    EXECUTION_CONDITION = /\b(?:
      procedimiento\s+(?:autorizado|de\s+seguridad) |
      verificaciones?\s+de\s+seguridad |
      (?:authori[sz]ed|safety)\s+procedure |
      safety\s+(?:checks?|verifications?) |
      l[eé]el[oa]\s+en\s+el\s+equipo |
      read\s+the\s+current\s+value
    )\b/ix
    MAX_RESULT_SENTENCES = 4
    INTERROGATIVE = /\A(?:(?:a|con|de|desde|en|hasta|para|por|sobre)\s+)?(?:qué|quién(?:es)?|cómo|cuál(?:es)?|cuándo|cuánt[oa]s?|(?:a)?dónde)\b/i

    def self.call(answer, session:, correlation_id:, locale:, repeated_question: nil)
      return unless answer.is_a?(String) && answer.present?

      new(answer, session:, correlation_id:, locale:, repeated_question:).call
    end

    def initialize(answer, session:, correlation_id:, locale:, repeated_question: nil)
      @answer = answer
      @session = session
      @correlation_id = correlation_id
      @locale = locale
      @repeated_question = repeated_question
      @english = locale.to_s.start_with?("en")
      @episode = Rag::ActiveEpisode.parse(session.active_episode)
      @outcome = Rag::CheckOutcome.current(episode: @episode, session:, correlation_id:)
      @reported_trial = session.diagnostic_turn_for(correlation_id) if session.respond_to?(:diagnostic_turn_for)
    end

    def call
      question = published_question
      before_action, other_conditions = execution_conditions.partition { |text| text.match?(/\A(?:antes de|before)\b/i) }
      solutions = manual_solutions
      # The safety condition for carrying out a solution is part of the step.
      return (before_action + solutions + other_conditions + [ question ]).compact.uniq.join(" ") if solutions.any?

      checks = if question
        statements.filter_map { |label, text| text if CHECK_LABELS.include?(label) }.first(recommendations.any? ? 3 : 1)
      end
      # With a question pending, the question is the next step; reading back
      # what the technician left unanswered only delays it.
      verification_notes = published_unverified.presence || (question ? [] : unverified)
      parts = (before_action + finding + other_conditions + deferred + verification_notes + Array(checks) + [ question ]).compact.uniq
      parts = without_passage_reading(parts, question) if question.present?
      parts.join(" ").presence
    end

    private

    # A list quoted from the manual (its solutions for a code) is what the
    # technician needs to hear: the line that introduces it and every item,
    # then the question. Recognized by its shape, whatever the wording: this
    # text no longer carries the [n] markers.
    def manual_solutions
      lines = @answer.lines.map(&:strip).reject(&:empty?)
      lines.each_with_index do |line, at|
        next unless line.delete("*").end_with?(":")

        items = lines.drop(at + 1).map { |item| item.sub(BULLET, "") }.take_while { |item| item.start_with?("«", "“", "\"") }
        next if items.empty?

        return [ plain(line), *items.filter_map { |item| detail(item) } ]
      end
      []
    end

    # The whole result is spoken: its first sentence often only states the
    # maneuver, and the outcome of the test comes after it.
    def finding
      observations = statements.reject { |label, _| UNVERIFIED_LABELS.include?(label) }
      finding = observations.find { |label, _| FINDING_LABELS.include?(label) }
      results = observations.select { |label, _| RESULT_LABELS.include?(label) }
      if results.any?
        introduction = observations.take_while { |label, _| RESULT_LABELS.exclude?(label) }
        intervention = introduction.find { |label, _| INTERVENTION_LABELS.include?(label) }
        results = results.reject { |_, text| text.match?(UNVERIFIED_STATEMENT) } if labeled_unverified.any?
        return [ finding&.last, intervention&.last, *results.first(MAX_RESULT_SENTENCES).map(&:last) ].compact
      end

      return recommendations.first(2) if recommendations.any?

      limit = @correlation_id.to_s.start_with?("photo:") ? 4 : 2
      observations.reject { |_, text| text.match?(UNNAMED_REJECTION) }.first(limit).map(&:last)
    end

    def recommendations
      @recommendations ||= begin
        candidates = statements.reject { |label, text| UNVERIFIED_LABELS.include?(label) || text.match?(NEGATED_RECOMMENDATION) }
        labeled = candidates.filter_map { |label, text| text if RECOMMENDATION_LABELS.include?(label) }
        labeled.presence || candidates.filter_map { |_, text| text if text.match?(RECOMMENDATION) }
      end
    end

    # The question is the next step. A sentence that reads a stored passage
    # stays in the written answer. The recommendation and the execution
    # condition are the step itself, so they stay in the speech.
    def without_passage_reading(parts, question)
      passages = heard_passages
      return parts if passages.empty?

      parts.reject { |text| passage_reading?(text, question, passages) }
    end

    def passage_reading?(text, question, passages)
      return false if text == question || text.match?(EXECUTION_CONDITION) || recommendations.include?(text)

      readings_of(text).any? do |reading|
        passages.any? { |passage| reads_passage?(reading, passage) }
      end
    end

    def reads_passage?(reading, passage)
      return true if located?(reading, passage)

      spoken_clauses(reading).any? { |clause| located?(clause, passage) } ||
        spoken_clauses(passage).any? { |clause| located?(clause, reading) }
    end

    def spoken_clauses(text)
      Rag::TurnSpans.fragments(text.to_s, Rag::TurnSpans::CLAUSE, source: "document").filter_map do |span|
        clause = span.text.strip.sub(/[#{Regexp.escape(Rag::TurnSpans::TRAILING_DELIMITER)}]+\z/, "")
        clause if clause.split.size >= Rag::CompanionClaimBacking::MIN_BACKING_WORDS
      end
    end

    def located?(quote, text)
      Rag::TurnPerception.locate(quote, text)["status"] == "located"
    end

    def readings_of(text)
      quote = text.to_s.strip
      trimmed = quote.sub(/[#{Regexp.escape(Rag::TurnSpans::TRAILING_DELIMITER)}]+\z/, "")
      [ quote, trimmed ].uniq.select { |reading| reading.split.size >= Rag::CompanionClaimBacking::MIN_BACKING_WORDS }
    end

    def heard_passages
      evidence = @session.case_evidence if @session.respond_to?(:case_evidence)
      return [] unless evidence.is_a?(Hash)

      Array(evidence["sources"] || evidence[:sources]).filter_map do |row|
        next unless row.is_a?(Hash)

        (row["text"] || row[:text]).to_s.presence
      end
    end

    # The safety boundary is the sentence the turn already published as one.
    # It is spoken with a recommendation or with the current question, and it
    # does not replace the finding.
    def execution_conditions
      return [] unless recommendations.any? || published_question

      statements.filter_map { |_, text| text if text.match?(EXECUTION_CONDITION) }
    end

    def published_unverified
      pending = labeled_unverified
      return statements.filter_map { |_, text| text if text.match?(UNVERIFIED_STATEMENT) } if pending.empty?

      intro = @english ? "Danebo recorded the following as unverified." : "Danebo dejó constancia de lo que falta verificar."
      [ intro, *pending ]
    end

    def labeled_unverified
      statements.filter_map { |label, text| text if UNVERIFIED_LABELS.include?(label) }
    end

    def statements
      @statements ||= extract_statements
    end

    def extract_statements
      notices = Rag::PendingQuestion.trailing_notice_lines(@locale)
      label = nil
      inline_label = false
      lines = @answer.lines.filter_map do |raw|
        line = raw.sub(BULLET, "").strip
        if line.blank?
          label = nil if inline_label
          next
        end
        next if notices.include?(line.squish)
        next if line.match?(Rag::PendingQuestion::PUBLICATION_LABEL) && !line.match?(LABEL)

        if line.match?(HEADING)
          label = section_label(line.sub(MARKDOWN_HEADING, "").delete("*").delete_suffix(":"))
          inline_label = false
          next
        end

        heading = LABEL.match(line)
        if heading
          label = section_label(heading[1] || heading[2])
          inline_label = true
        end
        [ label, line.sub(LABEL, "") ]
      end

      # Keep wrapped lines together in the sections the technician needs to hear.
      lines.chunk_while { |left, right| PRIORITY_LABELS.include?(left.first) && left.first == right.first }.flat_map do |group|
        label = group.first.first
        group.map(&:last).join("\n").split(Rag::PendingQuestion::SENTENCE_BREAK).filter_map do |fragment|
          # Keep standalone manual quotations in writing, except where they
          # are part of an explicitly published recommendation or result.
          if fragment.match?(MARKER) && fragment.match?(/[«“"]/)
            next unless PRIORITY_LABELS.include?(label) || CHECK_LABELS.include?(label) || fragment.match?(RECOMMENDATION) || @correlation_id.to_s.start_with?("photo:")
          end

          text = plain(fragment)
          [ label, sentence(text) ] if text.present? && !text.match?(QUESTION)
        end
      end
    end

    def section_label(text)
      text.strip.sub(/#{LABEL_QUALIFIER}\z/, "").downcase
    end

    def unverified
      details = @outcome.unverified.select { |row| row.correlation_id == @outcome.correlation_id && row.kind != "unverified" }
        .filter_map { |row| detail(row.text) }.uniq
      return [] if details.empty?

      intro = @english ? "The technician reported the following as unverified." : "El técnico informó que estos datos quedaron sin verificar."
      [ intro, *details ]
    end

    # Only a status deferral (a check left unverified because the test already
    # passed) is spoken. An older check deferred while another action guides the
    # turn is not retold: the current question or result already orients the next
    # step, and narrating the abandoned check duplicates it.
    def deferred
      return [] if recommendations.any? || @outcome.settled_this_turn?
      return [] if @reported_trial&.trial_outcomes.present? && @episode.pending_question.nil?

      @outcome.deferred.select { |row| row["cid"] == @outcome.correlation_id && row["src"] == "status" }.map do |row|
        topic = deferred_topic(row["text"])
        intro = @english ? "Danebo left a check unverified when the test passed." : "Danebo dejó una comprobación sin verificar al superarse la prueba."
        [ intro, topic ].compact.join(" ")
      end.uniq
    end

    def deferred_topic(value)
      text = plain(value)
      return detail(text) unless text.match?(QUESTION)

      # Retell an older check as reported speech, without asking it again.
      topic = text.gsub(QUESTION, "").strip
      return if topic.blank?
      return sentence(topic) if @english

      topic = topic.sub(/\A\p{Lu}(?=\p{Ll})/, &:downcase)
      connector = topic.match?(INTERROGATIVE) ? "" : "si "
      sentence("La comprobación era #{connector}#{topic}")
    end

    def published_question
      pending = @episode.pending_question
      return unless pending
      saved = plain(pending["question"])
      repeated = saved.present? && plain(@repeated_question) == saved
      return if !repeated && pending["asked_cid"].present? && pending["asked_cid"] != @correlation_id

      publication = @answer.lines.map { |line| plain(line) }.join("\n")
      question = plain(Rag::PendingQuestion.question_in(publication, locale: @locale))
      return unless question.present? && question == saved

      question.split(/(?<=[?？])\s*/).last
    end

    def detail(value)
      text = plain(value)
      sentence(text) if text.present? && !text.match?(QUESTION)
    end

    def sentence(text)
      text = text.sub(/\A\p{Ll}/, &:upcase)
      text.match?(/[.!…]\z/) ? text : "#{text.sub(/[,;:]\z/, '')}."
    end

    # «[4] da la misma opción» names the source as its subject; without the
    # marker the spoken sentence would have none.
    def plain(value)
      value.to_s.sub(LABEL, "").sub(/\A[[:space:]]*#{MARKER}[[:space:]]+(?=\p{Ll})/, @english ? "The source " : "La fuente ")
        .delete("*`«»“”\"")
        .sub(Rag::PendingQuestion::PUBLICATION_LABEL, "").gsub(/\[([^\]]+)\]\([^)]+\)/, '\1')
        .gsub(/\b(?:según|according to)\s+#{MARKER}\s*[,;:]?\s*/i, "")
        .gsub(MARKER, "").gsub(PAGE, " ").squish.gsub(/ +([,.!?])/, '\1')
        # A quote that ends its own sentence leaves two periods once unquoted.
        .gsub(/(?<!\.)([.!?])\.(?!\.)/, '\1')
    end
  end
end
