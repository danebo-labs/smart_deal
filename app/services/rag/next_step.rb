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
      @outcome = outcome
      @sources = sources
      @texts = technician_texts.map(&:to_s)
      @photo_context = photo_context
      @cid = correlation_id.to_s
      @locale = locale
      @unconfirmed_reference = unconfirmed_reference
      @episode = episode.is_a?(ActiveEpisode) ? episode : ActiveEpisode.parse(episode)
      evidence = self.class.indexed_evidence(@episode, @cid, @photo_context)
      @offer = self.class.offer(episode: @episode, outcome: outcome, diagnosis: diagnosis, evidence: evidence)
    end

    def self.offer(episode:, outcome:, diagnosis:, evidence: nil)
      episode = episode.is_a?(ActiveEpisode) ? episode : ActiveEpisode.parse(episode)
      required = AnswerContract.required_checks(episode)
      active = required.find { |check| check["question_id"] == episode.pending_question&.dig("id") }
      previous = outcome&.required&.find { |check| check["text"].present? }
      actions = []
      actions << "repetir" if active || previous
      actions << "nueva" if required.empty?

      candidate = "#{active['question_id']}.#{active['part_id']}" if required.one? && active
      if candidate
        if active["purpose"] != "diagnostic" || active["text"].blank?
          rejection = "cannot_defer_check"
        elsif AnswerContract.deferred?(episode, active["part_id"])
          rejection = "already_deferred"
        else
          actions << "nueva"
          defer = candidate
        end
      end
      actions << "cerrar" if closable?(diagnosis, required)

      { actions: actions, defer: defer, required: required, active: active, previous: previous,
        candidate: candidate, deferral_rejection: rejection, evidence: Array(evidence) }
    end

    # Observations selected on this turn, then the admitted photo's labels.
    # The offer block and the deferral check share this order.
    def self.indexed_evidence(episode, correlation_id, photo_context = nil)
      episode = episode.is_a?(ActiveEpisode) ? episode : ActiveEpisode.parse(episode)
      cid = correlation_id.to_s
      rows = Array(episode.observations).filter_map do |row|
        text = row["text"].to_s.squish
        text if text.present? && row["correlation_id"].to_s == cid
      end
      (rows + photo_labels(photo_context)).uniq
    end

    def call(field)
      decision, reason = proposed(field)
      decision ||= fallback(reason)
      if ValidationCapture.active?
        ValidationCapture.record(
          "companion_followup", "correlation_id" => @cid, "question" => field&.question, "accepted" => reason.nil?, "reason" => reason,
          "action" => decision.action.to_s, "dropped_body_questions" => field&.dropped_body_questions,
          "deferral_sources" => (recorded_sources(field) if decision.deferral&.dig("src") == "manual")
        )
      end
      decision
    end

    def self.closable?(diagnosis, required)
      return false unless diagnosis&.cleared_in_test?
      return required.empty? unless CheckOutcomeFlag.enabled?

      required.none? { |check| check["purpose"] == "safety" }
    end

    def self.photo_labels(photo_context)
      return [] unless photo_context

      labels = photo_context.observed_labels if photo_context.respond_to?(:observed_labels)
      if Array(labels).empty? && photo_context.respond_to?(:accepted_observation) &&
          (observation = photo_context.accepted_observation)
        labels = ActivePhotoContext.generation_labels(observation["visible_text"])
      end
      Array(labels).filter_map { |text| text.to_s.squish.presence }
    end

    private

    def proposed(field)
      return [ nil, "malformed_followup" ] if field && !field.well_formed

      case field&.action
      when "cerrar"
        return [ close, nil ] if field.question.nil? && @offer[:actions].include?("cerrar")

        [ nil, "closure_not_supported" ]
      when "repetir"
        return [ repeat, nil ] if @offer[:actions].include?("repetir")

        [ nil, "no_open_check" ]
      when "nueva"
        new_check(field)
      else
        [ nil, field ? "invalid_action" : "missing_followup" ]
      end
    end

    def new_check(field)
      deferral = nil
      if @offer[:required].any?
        unless @offer[:defer] && field.defer == @offer[:defer]
          reason = @offer[:deferral_rejection] if field.defer && field.defer == @offer[:candidate]
          return [ nil, reason || "pending_check_unresolved" ]
        end

        check = @offer[:active]
        return [ nil, "same_check" ] if field.question == check["text"]

        evidence = backing(field)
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

    def backing(field)
      why = field.reason_for_switch
      return unless why.present? && why.length <= PendingQuestion::MAX_WHY_CHARS
      return indexed_backing(field) if CheckOutcomeFlag.enabled? && field.evidence.present?
      return manual_backing(field) if CheckOutcomeFlag.enabled?
      return manual_backing(field) if deferral_sources(why).any?

      literal_backing(why)
    end

    def indexed_backing(field)
      index = Integer(field.evidence, exception: false)
      text = @offer[:evidence].to_a[index - 1] if index&.positive?
      return unless text

      located(text)
    end

    def manual_backing(field)
      cited = field.numbers.presence || field.reason_for_switch.to_s.scan(FollowupQuestion::CITATION).flatten
      source = deferral_sources(cited.map { |number| "[#{number}]" }.join).first
      source.except("number").merge("src" => "manual") if source
    end

    def literal_backing(why)
      fragments = why.scan(/«([^»]+)»|“([^”]+)”/).flatten.compact
      fragments = [ why ] if fragments.empty?
      fragments.each do |fragment|
        found = located(fragment)
        return found if found
      end
      nil
    end

    def located(fragment)
      start = @texts.first.to_s.index(fragment)
      return { "src" => "technician", "a" => start, "b" => start + fragment.length } if start

      photo = @photo_context&.reply_span(fragment)
      return unless photo

      { "src" => "photo", "a" => photo.fetch(:a), "b" => photo.fetch(:b), "photo_cid" => @photo_context.correlation_id }
    end

    def recorded_sources(field)
      cited = field.numbers.presence || field.reason_for_switch.to_s.scan(FollowupQuestion::CITATION).flatten
      deferral_sources(cited.map { |number| "[#{number}]" }.join)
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
      return repeat(reason) if @offer[:required].any?
      return close(reason) if @offer[:actions].include?("cerrar")

      Decision.new(:none, nil, nil, nil, reason)
    end

    def repeat(reason = nil)
      pending = if @offer[:active]
        @episode.pending_question.deep_dup
      elsif (previous = @offer[:previous])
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

    def close(reason = nil)
      Decision.new(:close, nil, nil, nil, reason)
    end
  end
end
