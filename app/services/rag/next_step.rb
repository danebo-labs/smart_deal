# frozen_string_literal: true

module Rag
  # Decides the follow-up against the episode that produced the answer.
  class NextStep
    Decision = Data.define(:action, :pending, :line, :deferral, :reason) do
      def repeat?
        action == :repeat
      end

      def closes?
        action == :close
      end

      def publish(text, locale:)
        missing = I18n.t("rag.next_step_missing", locale: locale, default: "The open check still needs an answer.") if repeat? && reason
        [ text, missing, line ].compact_blank.join("\n\n")
      end
    end

    def initialize(episode:, outcome:, diagnosis:, sources:, technician_texts:, photo_context:, correlation_id:, locale:,
                   unconfirmed_reference: false)
      @episode = episode
      @outcome = outcome
      @diagnosis = diagnosis
      @sources = sources
      @texts = technician_texts.map(&:to_s)
      @photo_context = photo_context
      @cid = correlation_id.to_s
      @locale = locale
      @unconfirmed_reference = unconfirmed_reference
      @required = AnswerContract.required_checks(episode)
      @active_check = @required.find { |check| check["question_id"] == episode.pending_question&.dig("id") }
    end

    def call(field)
      decision, reason = proposed(field)
      decision ||= fallback(reason)
      if ValidationCapture.active?
        ValidationCapture.record(
          "companion_followup", "correlation_id" => @cid, "question" => field&.question, "accepted" => reason.nil?, "reason" => reason,
          "action" => decision.action.to_s, "dropped_body_questions" => field&.dropped_body_questions,
          "deferral_sources" => (deferral_sources(field.reason_for_switch) if decision.deferral&.dig("src") == "manual")
        )
      end
      decision
    end

    def self.closable?(diagnosis, required)
      diagnosis&.cleared_in_test? && required.empty?
    end

    private

    def proposed(field)
      return [ nil, "malformed_followup" ] if field && !field.well_formed

      case field&.action
      when "cerrar"
        return [ close, nil ] if field.question.nil? && closable?

        [ nil, "closure_not_supported" ]
      when "repetir"
        return [ repeat, nil ] if repeatable?

        [ nil, "no_open_check" ]
      when "nueva"
        new_check(field)
      else
        [ nil, field ? "invalid_action" : "missing_followup" ]
      end
    end

    def new_check(field)
      deferral = nil
      if @required.any?
        check = @active_check if @required.one?
        return [ nil, "pending_check_unresolved" ] unless check && field.defer == "#{check['question_id']}.#{check['part_id']}"
        return [ nil, "cannot_defer_check" ] unless check["purpose"] == "diagnostic" && check["text"].present?
        return [ nil, "already_deferred" ] if AnswerContract.deferred?(@episode, check["part_id"])
        return [ nil, "same_check" ] if field.question == check["text"]

        evidence = backing(field.reason_for_switch)
        return [ nil, "unsupported_deferral" ] unless evidence

        prior_cid = check["asked_cid"] || @outcome&.required&.find { |row| row["part_id"] == check["part_id"] }&.dig("asked_cid")
        return [ nil, "check_publication_missing" ] unless prior_cid

        deferral = check.slice("question_id", "part_id").merge(evidence, "why" => field.reason_for_switch, "asked_cid" => prior_cid)
      elsif field.defer
        return [ nil, "no_open_check" ]
      end

      return [ nil, "invalid_question_markup" ] if field.question.to_s.match?(/[<>]/)

      reason = FollowupQuestion.rejection(field, @sources, @texts, @episode, @outcome, @unconfirmed_reference,
                                          check_continuity: false)
      return [ nil, reason ] if reason

      purpose = PendingQuestion.purpose_for_followup(field.purpose)
      return [ nil, "invalid_purpose" ] unless purpose

      marks = field.numbers.map { |number| " [#{number}]" }.join
      pending = PendingQuestion.from_publication(field.question + marks, sources: @sources, locale: @locale)
      return [ nil, "pending_shape" ] unless pending
      return [ nil, "same_check" ] if deferral && pending.fetch("question") == @episode.pending_question&.dig("question")

      line = pending.fetch("question") + marks
      pending["purpose"] = purpose
      why = field.why || (field.reason_for_switch unless deferral)
      pending["why"] = why.first(PendingQuestion::MAX_WHY_CHARS) if why
      decision = Decision.new(:new, pending, line, deferral, nil)
      error = ActiveEpisodeTurn.apply_next_step!(@episode.fork, decision, @cid)
      error ? [ nil, error ] : [ decision, nil ]
    end

    def backing(why)
      return unless why.present? && why.length <= PendingQuestion::MAX_WHY_CHARS

      manual = deferral_sources(why).first
      return manual.except("number").merge("src" => "manual") if manual

      fragments = why.scan(/«([^»]+)»|“([^”]+)”/).flatten.compact
      fragments = [ why ] if fragments.empty?
      fragments.each do |fragment|
        start = @texts.first.to_s.index(fragment)
        return { "src" => "technician", "a" => start, "b" => start + fragment.length } if start

        photo = @photo_context&.reply_span(fragment)
        if photo
          return { "src" => "photo", "a" => photo.fetch(:a), "b" => photo.fetch(:b), "photo_cid" => @photo_context.correlation_id }
        end
      end
      nil
    end

    def deferral_sources(why)
      why.scan(FollowupQuestion::CITATION).flatten.filter_map do |number|
        source = FollowupQuestion.source_numbered(@sources, number.to_i)
        next unless FollowupQuestion.applicable?(source)

        document = source["document_key"].presence || source["document"].presence
        page = source["page"].presence
        { "number" => number.to_i, "doc" => document.to_s.first(240), "page" => page.to_s.first(12) } if document && page
      end
    end

    def fallback(reason)
      return repeat(reason) if @required.any?
      return close(reason) if closable?

      Decision.new(:none, nil, nil, nil, reason)
    end

    def repeatable?
      @active_check.present? || previous_required_check.present?
    end

    def repeat(reason = nil)
      pending = if @active_check
        @episode.pending_question.deep_dup
      elsif (previous = previous_required_check)
        {
          "type" => "documented_context", "id" => previous["question_id"], "question" => previous["text"],
          "parts" => [ { "id" => previous["part_id"], "role" => "main", "text" => previous["text"] } ],
          "targets" => [], "purpose" => previous["purpose"]
        }
      end
      return Decision.new(:none, nil, nil, nil, reason) unless pending

      pending["purpose"] ||= "diagnostic"
      Decision.new(:repeat, pending, pending.fetch("question"), nil, reason)
    end

    def previous_required_check
      @outcome&.required&.find { |check| check["text"].present? }
    end

    def close(reason = nil)
      Decision.new(:close, nil, nil, nil, reason)
    end

    def closable?
      self.class.closable?(@diagnosis, @required)
    end
  end
end
