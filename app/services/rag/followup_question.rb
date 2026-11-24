# frozen_string_literal: true

module Rag
  # Stage 2, FIELD_CHECK_OUTCOME on, direct companion turn. The minimal O3
  # contract of the design: the generator returns its one follow-up question
  # as a field, apart from the prose, and Ruby decides whether that field is
  # published. The same decided question is appended to the published text
  # and installed as the pending, so publication and persistence cannot
  # disagree, and the prose guards never see (and never cut) the question.
  #
  # Provenance is what is checked, not wording:
  # - origen="terreno": a clarification of what the technician observes,
  #   measured or did. Valid without a citation. It may not attribute itself
  #   to the manual and may not carry a value the technician did not give.
  # - origen="manual" fuente="n": a check the manual indicates. Each cited
  #   number has to be a citable, applicable source of this turn, and the
  #   terminals and values the question names have to be in those sources or
  #   in the technician's own words. A question that asks the technician to
  #   operate (measure, connect, adjust...) also needs a cited passage that
  #   directs that operation: a table that only names the terminals and their
  #   function does not back a measurement between them.
  # On a reference answer whose identity is not confirmed, the prose may not
  # direct a maneuver, measurement or connection, and neither may the field.
  # Either kind is dropped when it asks again a datum the technician declared
  # unverified, a check already answered, or only what this turn reported.
  #
  # Without the field the text follows the prose path as before.
  module FollowupQuestion
    TAG = %r{<seguimiento\b([^>]*)>(.*?)(?:</seguimiento>|\z)}im
    STRAY_TAG = %r{</?seguimiento\b[^>]*>}i
    ORIGINS = %w[terreno manual].freeze
    MAX_CHARS = PendingQuestion::MAX_QUESTION_CHARS
    CITATION = /\[(\d+)\]/
    ATTRIBUTION = /\b(?:seg[uú]n\s+(?:el|la|los|las)\s+(?:manual|fuente|esquema|documentaci[oó]n|plano)|(?:el|la)\s+(?:manual|fuente|documentaci[oó]n)\s+(?:indica|dice|pide|establece|recomienda|exige))\b/i
    VALUE = /[+\-−]?\d+(?:[.,]\d+)?\s*(?:v(?:cc|ca|ac|dc)?|volts?|voltios|a|ma|hz|mm|cm|bar|ohm|Ω|°c)(?![[:alnum:]])/i
    TERMINAL = %r{(?<![[:alnum:]])[A-Z]{1,4}-?\d+[A-Z0-9]*(?:/[A-Z0-9]+[+\-−]?)?(?![[:alnum:]])}
    STOPWORDS = %w[
      que cual cuales como cuando donde quien el la los las un una unos unas de del en con por para se su sus es son
      esta estan este esa ese eso esto hay al lo le les y o ni si no ya tu te mi me ahora sigue siguen mismo misma
      todavia aun algun alguna alguno algo tras sobre entre desde hasta cada otra otro muy mas pero porque
    ].freeze
    SIMILAR = 0.6
    # A measurement asked of the technician, and the verbs with which a
    # manual (es, pt, en) directs one. Folded text: no accents, lower case.
    MEASUREMENT_REQUEST = /\b(?:mide|mida|midan|medir|medicion|measure)\b/
    # A reading asked for in other words: a quantity or instrument, or a
    # value at a terminal. A reading the technician already took is asked in
    # the past and is not a new measurement.
    READING_WORD = /\b(?:tension|voltaje|voltage|corriente|continuidad|resistencia|lectura|multimetro|voltimetro|tester|polimetro)\b/
    PAST_READING = /\b(?:midio|mediste|midieron|medido|obtuvo|obtuviste|leyo|leiste|marco|registro|dio|volvio|quedo|tomo|tomaste)\b/
    # "¿Está conectado?" asks a state. A participle is not an instruction.
    PARTICIPLE = /\b\p{L}+(?:ado|ada|ados|adas|ido|ida|idos|idas)\b/i
    MEASUREMENT_DIRECTED = /
      \b(?:mide|mida|medir|meca|medicao|medicion|measure|measuring|measurement)\b |
      \b(?:verifi(?:car|que|ca)|comprob(?:ar)|comprueb[ae]|confer(?:ir|e)|confira|check|test(?:ar|e))\b
        .{0,40}\b(?:tensao|tension|voltage|voltaje|corrente|corriente|continuidade?|resistencia)\b
    /x
    # Any other operation directed by the source. "Ponto para ligar" names
    # what a terminal is for; it is not an instruction, so bare "ligar" is out.
    OPERATION_DIRECTED = /
      #{MEASUREMENT_DIRECTED.source} |
      \b(?:verifi(?:car|que|ca)|comprob(?:ar)|comprueb[ae]|confer(?:ir|e)|confira|check|test(?:ar|e))\b |
      \b(?:ajust(?:ar|e|a)|regul(?:ar|e)|calibr(?:ar|e)|program(?:ar|e)|parametriz(?:ar|e))\b |
      \b(?:conect(?:ar|e)|desconect(?:ar|e)|ligue|deslig(?:ar|ue)|connect|disconnect)\b |
      \b(?:puente(?:ar|e)|fazer\s+ponte|faca\s+ponte|bridge|jumper)\b |
      \b(?:retir(?:ar|e)|substitu(?:ir|a)|sustitu(?:ir|ya)|reemplaz(?:ar|e)|replace|remove)\b |
      \b(?:pulse|pulsar|pressione|pressionar|press|reset(?:ar|e)?|rearm(?:ar|e))\b
    /x

    Field = Data.define(:body, :origin, :numbers, :question, :dropped_body_questions, :part, :datum, :evidence, :reason_for_switch, :purpose, :why)
    Decision = Struct.new(:question, :origin, :numbers, :reason, :purpose, :continuation, :why, keyword_init: true) do
      def valid?
        reason.nil?
      end
    end

    module_function

    # nil when the draft carries no field: the prose path decides.
    def extract(text)
      raw = text.to_s
      matches = raw.to_enum(:scan, TAG).map { Regexp.last_match }
      return nil if matches.empty?

      last = matches.last
      attributes = last[1].to_s
      inner = last[2].to_s
      numbers = (attributes[/fuentes?\s*=\s*"([^"]*)"/i, 1].to_s.scan(/\d+/) + inner.scan(CITATION).flatten).map(&:to_i).uniq
      origin = attributes[/origen\s*=\s*"([^"]*)"/i, 1].to_s.strip.downcase
      question = inner.gsub(CITATION, "").gsub(/\s+([?？])/, '\1').squish
      body, dropped = without_questions(raw.gsub(TAG, "").gsub(STRAY_TAG, ""))
      Field.new(body: body, origin: origin, numbers: numbers, question: question.presence, dropped_body_questions: dropped,
                part: attribute(attributes, "parte"), datum: attribute(attributes, "dato"),
                evidence: attribute(attributes, "evidencia"), reason_for_switch: attribute(attributes, "motivo"),
                purpose: attribute(attributes, "finalidad"), why: attribute(attributes, "motivo_pregunta"))
    end

    def attribute(attributes, name)
      attributes[/(?:\A|\s)#{name}\s*=\s*"([^"]*)"/i, 1].to_s.squish.presence
    end

    # sources: the numbered list the answer was generated from.
    # technician_texts: the technician's words in this case, current turn first.
    # unconfirmed_reference: a reference answer whose identity is not confirmed.
    def decide(field, sources:, technician_texts:, episode: nil, outcome: nil, unconfirmed_reference: false, diagnosis: nil)
      reason = rejection(field, sources, Array(technician_texts).map(&:to_s), episode, outcome, unconfirmed_reference)
      purpose = (PendingQuestion::PURPOSES.include?(field.purpose) ? field.purpose : "unclassified") if diagnosis
      reason ||= "diagnosis_complete_in_test" if diagnosis&.closes?(episode) && purpose != "safety"
      pending = episode&.pending_question
      continuation, continuity_error = pending_continuation(field, episode, pending) if pending&.dig("purpose")
      reason ||= continuity_error
      origin = field.numbers.any? ? "manual" : field.origin
      decision = Decision.new(question: field.question, origin: origin, numbers: field.numbers, reason: reason,
                              purpose: purpose, continuation: continuation, why: (field.why if diagnosis))
      record(field, decision)
      decision
    end

    # The published paragraph. A manual question carries its citations on
    # its own line, which is where PendingQuestion reads the targets.
    def line(decision)
      return nil unless decision&.valid?

      marks = decision.origin == "manual" ? decision.numbers.map { |number| " [#{number}]" }.join : ""
      "#{decision.question}#{marks}"
    end

    def publish(text, decision)
      [ text.to_s.strip, line(decision) ].compact_blank.join("\n\n")
    end

    # The pending the published text installs: the same question, read by
    # the one pending writer, and nothing when it is not in the text.
    def pending(text, decision, sources:, locale:)
      return nil unless decision&.valid?

      stored = PendingQuestion.from_publication(line(decision), sources: sources, locale: locale)
      return unless stored && text.to_s.include?(stored["question"])

      if decision.continuation
        question, part = decision.continuation
        parts = question.fetch("parts").map { |row| row == part ? row.merge("text" => stored["question"]) : row }
        stored["why"] = question["why"] if CheckOutcomeFlag.enabled? && question["why"]
        return stored.merge("id" => question["id"], "parts" => parts, "purpose" => question["purpose"])
      end
      stored["purpose"] = decision.purpose if decision.purpose
      stored["why"] = decision.why.squish.first(PendingQuestion::MAX_WHY_CHARS) if CheckOutcomeFlag.enabled? && decision.why.present?
      stored
    end

    # Additional evidence can leave the published check open. Reuse its
    # exact wording and identity. A different check needs a ledger transition.
    def republish_pending(episode, sources:, technician_texts:)
      question = episode&.pending_question
      return unless question&.dig("purpose").present? && Array(question["targets"]).empty?

      parts = AnswerContract.open_parts(episode)
      return unless parts.one? && parts.sole["text"] == question["question"]

      field = extract('<seguimiento origen="terreno">' + question["question"] + '</seguimiento>')
      return unless field

      decide(field, sources: sources, technician_texts: technician_texts, episode: episode, unconfirmed_reference: true)
    end

    def pending_continuation(field, episode, pending)
      unresolved = AnswerContract.unresolved_diagnostic_checks(episode).select { |row| row["question_id"] == pending["id"] }
      return [] if unresolved.empty?

      part = unresolved.first
      stable = unresolved.one? && field.question == pending["question"] && part["text"] == pending["question"]
      return [ nil, "pending_check_unresolved" ] unless stable

      [ [ pending, pending.fetch("parts").find { |row| row["id"] == part["part_id"] } ], nil ]
    end

    def rejection(field, sources, texts, episode, outcome, unconfirmed_reference = false)
      question = field.question.to_s
      return "empty" if question.blank?
      return "not_one_question" unless question.count("?？") == 1 && question.match?(PendingQuestion::QUESTION_END)
      return "too_long" if question.length > MAX_CHARS

      origin = field.numbers.any? ? "manual" : field.origin
      return "origin" unless ORIGINS.include?(origin)
      return "operation_on_unconfirmed_reference" if unconfirmed_reference && operation?(question, texts)

      provenance = origin == "manual" ? manual_rejection(field, sources, texts) : field_rejection(question, sources, texts)
      return provenance if provenance
      return "declared_unverified" if episode && DeclaredUnverified.repeated_question?(question, episode)

      return "already_answered" if already_answered?(question, texts.first.to_s, outcome)

      continuity_rejection(field, texts.first.to_s, outcome)
    end

    # Part and datum are references, not similarity checks on the generated
    # question. Ruby checks their provenance. The prompt governs which piece
    # is unanswered and the semantic relation of the question to that piece.
    def continuity_rejection(field, current, outcome)
      parts = outcome&.followup_parts
      return if parts.blank?

      part = parts.find { |candidate| candidate.ref == field.part }
      return "unbound_followup_part" unless part
      return "unbound_followup_datum" unless field.datum.present? && part.question.squish.include?(field.datum)
      return if field.evidence.nil? && field.reason_for_switch.nil?

      unless field.reason_for_switch.present? && field.evidence.present? &&
          outcome.followup_branch_evidence.include?(field.evidence) && current.squish.include?(field.evidence)
        return "unsupported_followup_switch"
      end

      nil
    end

    def manual_rejection(field, sources, texts)
      return "manual_without_source" if field.numbers.empty?

      cited = field.numbers.map { |number| source_numbered(sources, number) }
      return "source_not_citable" if cited.any? { |source| !applicable?(source) }

      contents = cited.map { |source| CompanionTurnPublication.content_of(source) }
      return "term_not_in_source" unless terms(field.question).all? { |term| stated?(term, contents + texts) }

      "action_not_in_source" if operation?(field.question, texts) && !action_directed?(field.question, contents, texts)
    end

    # A clarification asks the technician. It does not speak for the manual
    # and does not bring a documented value without the source that has it.
    # It may name a documented terminal to locate a part; an operation on a
    # terminal only the manual names is a manual check and needs its source.
    def field_rejection(question, sources, texts)
      return "attributed_without_source" if question.match?(ATTRIBUTION)
      return "documented_value_without_source" unless question.scan(VALUE).all? { |value| stated?(value, texts) }

      contents = Array(sources).map { |source| CompanionTurnPublication.content_of(source) }
      named = question.scan(TERMINAL)
      return "term_not_in_case" unless named.all? { |term| stated?(term, texts + contents) }

      "manual_check_without_source" if operation?(question, texts) && named.any? { |term| !stated?(term, texts) }
    end

    # The closed operation lexicon the unconfirmed-reference guard applies to
    # envelope fields, with no exemption for a qualified reference.
    def operation?(question, texts)
      measurement_request?(question, texts) ||
        DocumentIdentityScope.unconfirmed_operation?(question.gsub(PARTICIPLE, ""), texts.first)
    end

    def measurement_request?(question, texts)
      words = fold_words(question)
      return true if words.match?(MEASUREMENT_REQUEST)
      return false if words.match?(PAST_READING)
      return true if words.match?(READING_WORD)

      question.match?(TERMINAL) && question.scan(VALUE).any? { |value| !stated?(value, texts) }
    end

    # A cited passage about the terminals the question names (any passage
    # when it names none) has to direct the same kind of operation.
    def action_directed?(question, contents, texts)
      named = question.scan(TERMINAL).map { |term| fold(term).split("/").reject(&:empty?) }
      directed = measurement_request?(question, texts) ? MEASUREMENT_DIRECTED : OPERATION_DIRECTED
      passages(contents).any? do |passage|
        folded = fold(passage)
        (named.empty? || named.any? { |parts| parts.all? { |part| folded.include?(part) } }) &&
          fold_words(passage).match?(directed)
      end
    end

    def passages(contents)
      contents.flat_map { |content| content.to_s.split(/\n+|(?<=[.;])\s+/) }.map(&:strip).reject(&:empty?)
    end

    def fold_words(text)
      I18n.transliterate(text.to_s).downcase
    end

    # A check already answered, asked again in other words; or a question
    # whose every content word is what this turn already reported.
    def already_answered?(question, current, outcome)
      words = content_words(question)
      return false if words.size < 2

      answered = Array(outcome&.active).select { |part| part.state == "complete" }.map(&:text) +
        Array(outcome&.closed).select { |row| row.state == "complete" }.map(&:question)
      return true if answered.compact.any? { |asked| similarity(words, content_words(asked)) >= SIMILAR }

      (words - content_words(current)).empty?
    end

    def similarity(left, right)
      return 0.0 if left.empty? || right.empty?

      (left & right).size.to_f / (left | right).size
    end

    def content_words(text)
      I18n.transliterate(text.to_s).downcase.scan(/[a-z0-9+]+/).filter_map { |word|
        next if STOPWORDS.include?(word)
        next if word.length < 3 && !word.match?(/\d/)

        word.match?(/\d/) ? word : word.first(5)
      }.uniq
    end

    def terms(question)
      question.scan(TERMINAL) + question.scan(VALUE)
    end

    def stated?(term, texts)
      parts = fold(term).split("/").reject(&:empty?)
      parts.all? { |part| texts.any? { |text| fold(text).include?(part) } }
    end

    def fold(text)
      I18n.transliterate(text.to_s).downcase.tr("−", "-").gsub(/\s+/, "")
    end

    def source_numbered(sources, number)
      list = Array(sources)
      if list.any? { |entry| entry.is_a?(Hash) && entry.key?("number") }
        list.find { |entry| entry.is_a?(Hash) && entry["number"] == number }
      elsif number.positive?
        list[number - 1]
      end
    end

    def applicable?(source)
      source.is_a?(Hash) && CompanionTurnPublication.citable_source?(source) &&
        source["reference_only"] != true && source["applicability"].to_s != "reference_only"
    end

    # One question per turn: the field is that question. A sentence of the
    # prose that asks is a second one.
    def without_questions(text)
      dropped = []
      blocks = text.to_s.split(/\n{2,}/).filter_map do |block|
        kept = block.split(PendingQuestion::SENTENCE_BREAK).reject do |sentence|
          asks = sentence.match?(/¿[^¿?？]*[?？]/) || sentence.strip.match?(/[?？]\z/)
          dropped << sentence.strip if asks
          asks
        end
        kept.join(" ").sub(PendingQuestion::LABEL_TAIL, "").strip.presence
      end
      [ blocks.join("\n\n"), dropped ]
    end

    def record(field, decision)
      return unless ValidationCapture.active?

      ValidationCapture.record(
        "companion_followup",
        "origin" => field.origin, "numbers" => field.numbers, "question" => field.question,
        "accepted" => decision.valid?, "reason" => decision.reason,
        "purpose" => decision.purpose,
        "dropped_body_questions" => field.dropped_body_questions, "part" => field.part, "datum" => field.datum,
        "branch_evidence" => field.evidence, "branch_reason" => field.reason_for_switch
      )
    end
  end
end
