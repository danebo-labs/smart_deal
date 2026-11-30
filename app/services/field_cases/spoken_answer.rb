# frozen_string_literal: true

module FieldCases
  # Selects from the definitive answer and its episode. The saved speech
  # belongs to that turn, even if later turns change the case's checks.
  class SpokenAnswer
    MARKER = /\[(?:F|p\.?\s*\d+|\d+(?:\s*[,;–-][^\]\n]*)?)\]/i
    PAGE = /\s*\(?(?<!\p{L})(?:p{1,2}\.|págs?\.?|páginas?|pages?)\s*\d+(?:\s*[-–]\s*\d+)?\)?/i
    BULLET = /\A\s*(?:[-•*]|\d+[.)])\s+/
    HEADING = /\A\s*(?:\#{1,6}\s+.*|\*\*[^.!?¿*]+\*\*:?|[^.!?¿:]+:)\s*\z/
    FINDING_LABELS = %w[hallazgo finding].freeze
    RESULT_LABELS = %w[resultado result].freeze
    UNVERIFIED_LABELS = [ "pendiente", "pendientes", "sin verificar", "unverified" ].freeze
    PLAIN_LABELS = (FINDING_LABELS + RESULT_LABELS + UNVERIFIED_LABELS + %w[manual foto photo]).freeze
    LABEL = /\A\s*(?:\*\*([^*:]+)(?::\*\*|\*\*:)|(#{PLAIN_LABELS.join('|')}):)[ \t]*/i
    QUESTION = /[¿?？]/
    INTERROGATIVE = /\A(?:(?:a|con|de|desde|en|hasta|para|por|sobre)\s+)?(?:qué|quién(?:es)?|cómo|cuál(?:es)?|cuándo|cuánt[oa]s?|(?:a)?dónde)\b/i

    def self.call(answer, session:, correlation_id:, locale:)
      return unless answer.is_a?(String) && answer.present?

      new(answer, session:, correlation_id:, locale:).call
    end

    def initialize(answer, session:, correlation_id:, locale:)
      @answer = answer
      @correlation_id = correlation_id
      @locale = locale
      @english = locale.to_s.start_with?("en")
      @episode = Rag::ActiveEpisode.parse(session.active_episode)
      @outcome = Rag::CheckOutcome.current(episode: @episode, session:, correlation_id:)
    end

    def call
      (finding + unverified + deferred + published_unverified + [ published_question ]).compact.join(" ").presence
    end

    private

    def finding
      observations = statements.reject { |label, _| UNVERIFIED_LABELS.include?(label) }
      finding = observations.find { |label, _| FINDING_LABELS.include?(label) }
      result = observations.find { |label, _| RESULT_LABELS.include?(label) }
      return [ finding.last, result.last ] if finding && result

      observations.first(2).map(&:last)
    end

    def published_unverified
      pending = statements.filter_map { |label, text| text if UNVERIFIED_LABELS.include?(label) }
      return [] if pending.empty?

      intro = @english ? "Danebo recorded the following as unverified." : "Danebo dejó constancia de lo que falta verificar."
      [ intro, *pending ]
    end

    def statements
      @statements ||= extract_statements
    end

    def extract_statements
      notices = Rag::PendingQuestion.trailing_notice_lines(@locale)
      @answer.lines.flat_map do |raw|
        next [] if raw.match?(HEADING) || notices.include?(raw.squish)

        line = raw.sub(BULLET, "")
        next [] if line.strip.match?(Rag::PendingQuestion::PUBLICATION_LABEL)

        heading = LABEL.match(line)
        label = heading && (heading[1] || heading[2]).strip.downcase
        line.sub(LABEL, "").split(Rag::PendingQuestion::SENTENCE_BREAK).filter_map do |fragment|
          # Direct quotations from a cited source stay in the written answer.
          next if fragment.match?(MARKER) && fragment.match?(/[«“"]/)

          text = plain(fragment)
          [ label, sentence(text) ] if text.present? && !text.match?(QUESTION)
        end
      end
    end

    def unverified
      details = @outcome.unverified.reject { |row| row.kind == "unverified" }
        .filter_map { |row| detail(row.text) }.uniq
      return [] if details.empty?

      intro = @english ? "The technician reported the following as unverified." : "El técnico informó que estos datos quedaron sin verificar."
      [ intro, *details ]
    end

    def deferred
      @outcome.deferred.map do |row|
        topic = deferred_topic(row["text"])
        if row["src"] == "status"
          intro = @english ? "Danebo left a check unverified when the test passed." : "Danebo dejó una comprobación sin verificar al superarse la prueba."
          next [ intro, topic ].compact.join(" ")
        end

        basis = {
          "technician" => [ "a partir de lo informado por el técnico", "based on the technician's report" ],
          "photo" => [ "a partir de lo observado en la foto", "based on the observation in the photo" ],
          "manual" => [ "con respaldo del manual", "based on the manual" ]
        }[row["src"]]
        intro = @english ? "Danebo deferred a check" : "Danebo aplazó una comprobación"
        intro = [ intro, basis&.fetch(@english ? 1 : 0) ].compact.join(" ")
        [ sentence(intro), topic, detail(row["why"]) ].compact.join(" ")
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
      return if pending["asked_cid"].present? && pending["asked_cid"] != @correlation_id

      publication = @answer.lines.map { |line| plain(line) }.join("\n")
      question = plain(Rag::PendingQuestion.question_in(publication, locale: @locale))
      saved = plain(pending["question"])
      return unless question.present? && question == saved

      question.split(/(?<=[?？])\s*/).last
    end

    def detail(value)
      text = plain(value)
      sentence(text) if text.present? && !text.match?(QUESTION)
    end

    def sentence(text)
      text.match?(/[.!…]\z/) ? text : "#{text.sub(/[,;:]\z/, '')}."
    end

    def plain(value)
      value.to_s.sub(LABEL, "").delete("*`«»“”\"")
        .sub(Rag::PendingQuestion::PUBLICATION_LABEL, "").gsub(/\[([^\]]+)\]\([^)]+\)/, '\1')
        .gsub(/\b(?:según|according to)\s+#{MARKER}\s*[,;:]?\s*/i, "")
        .gsub(MARKER, "").gsub(PAGE, " ").squish.gsub(/ +([,.!?])/, '\1')
    end
  end
end
