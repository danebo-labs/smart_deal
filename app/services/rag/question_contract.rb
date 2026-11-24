# frozen_string_literal: true

module Rag
  # Stage 2, FIELD_CHECK_OUTCOME on, for a draft that asks in its prose (no
  # <seguimiento> field, see Rag::FollowupQuestion). Prose cannot say whether
  # a question is a field clarification or a manual check, so the strict
  # reading applies: one question, and once this turn
  # closed the active check with nothing owed (CheckOutcome#closes_clean?) a
  # new question is published only when its own line stands on a cited source.
  # A question that cites nothing is cut and no pending is installed: the
  # pending writer (PendingQuestion.from_publication) reads the text this
  # returns.
  #
  # A question with no citation and no closed check stays. A first question
  # of a case, or a clarification such as «¿cuál de las dos paradas?», has
  # nothing to cite, and from_publication stores it with targets: [].
  #
  # Backing is what from_publication would store as targets: the sources the
  # line's paragraph cites (before or after the question), or the labelled
  # check paragraph right above it. A reference-only source is no backing.
  # A labelled instruction without "?" counts as the question (guion 26 T4).
  # Only text is cut. The control never publishes nothing: a text that would
  # end empty is kept. Flag off: the text unchanged.
  module QuestionContract
    Result = Data.define(:text, :dropped)

    module_function

    # sources is the numbered list the answer was generated from.
    def call(text, closes_clean:, sources: [], locale: I18n.locale)
      body = text.to_s
      return Result.new(text: body, dropped: []) unless CheckOutcomeFlag.enabled? && body.present?

      line = PendingQuestion.check_line(body, locale)
      return Result.new(text: body, dropped: []) unless line

      dropped = []
      current = without_earlier_questions(body, line, sources, dropped)
      current = without_unbacked_check(current, line, sources, locale, dropped) if closes_clean
      if dropped.any? && ValidationCapture.active?
        ValidationCapture.record("companion_question_contract", "dropped" => dropped, "closes_clean" => closes_clean)
      end
      Result.new(text: current, dropped: dropped)
    end

    # The pending is the last question. An earlier line that is only a
    # question and cites nothing is a second question.
    def without_earlier_questions(body, line, sources, dropped)
      lines = body.lines.map(&:strip)
      last = lines.rindex { |candidate| candidate.include?(line) }
      return body if last.nil?

      lines.first(last).reduce(body) do |current, candidate|
        next current unless only_question?(candidate) && PendingQuestion.targets_for(current, candidate, sources).empty?

        trimmed = PendingQuestion.without_question(current, candidate)
        next current if trimmed.blank?

        dropped << candidate
        trimmed
      end
    end

    def without_unbacked_check(body, line, sources, locale, dropped)
      return body if PendingQuestion.targets_for(body, line, sources).any?

      fragment = line.match?(PendingQuestion::QUESTION_END) ? PendingQuestion.publication_question(line) : line
      return body if fragment.blank?

      trimmed = PendingQuestion.without_question(body, fragment)
      return body if trimmed.blank?

      dropped << fragment
      trimmed
    end

    def only_question?(line)
      text = line.sub(/\A(?:[-•]|\*(?=\s))\s+/, "").sub(PendingQuestion::PUBLICATION_LABEL, "")
      text.match?(/\A¿[^¿?？]{1,200}[?？]\z/)
    end
  end
end
