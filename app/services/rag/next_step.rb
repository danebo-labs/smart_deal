# frozen_string_literal: true

module Rag
  # Decides the follow-up against the episode that produced the answer.
  class NextStep
    Decision = Data.define(:action, :pending, :line, :deferral, :reason, :prior_test, :intervention_blocked, :reference_unavailable) do
      def initialize(prior_test: nil, intervention_blocked: false, reference_unavailable: false, **attributes)
        super(prior_test: prior_test, intervention_blocked: intervention_blocked, reference_unavailable: reference_unavailable, **attributes)
      end

      def repeat?
        action == :repeat
      end

      def closes?
        action == :close
      end

      def publish(text, locale:)
        if intervention_blocked
          key = reference_unavailable ? "reference_unavailable_for_intervention" : "intervention_blocked"
          text = I18n.t("rag.#{key}", locale: locale)
        elsif prior_test
          result = prior_test.results.join(" ")
          key = closes? ? "confirmed" : "reported"
          text = I18n.t("rag.prior_test_#{key}", locale: locale, result: result)
          if closes? && prior_test.unverified.any?
            text = [ text, I18n.t("rag.prior_test_unverified", locale: locale, details: prior_test.unverified.join(" / ")) ].join("\n\n")
          end
        end
        [ text, line ].compact_blank.join("\n\n")
      end

      # The pending of a new documented question is decided before the prose
      # is final, from the question alone. Published after that prose, it keeps
      # the sources the paragraph right before it cites (PendingQuestion.
      # preceding_targets). Repeats, closes and questions that already have
      # targets are returned as they are.
      # The sources are kept only as far as the episode has room for them: the
      # pending is validated with all of them, then with the first, then with
      # none, so a tight episode never refuses the question the technician is
      # about to see (Thyssen T3, 20261127T170944Z: `pending_overflow` left the
      # answered pending stored). No episode given, no room check.
      def backed_by(text, sources:, locale:, episode: nil, correlation_id: nil)
        return self unless action == :new && line.present? && pending.is_a?(Hash)
        return self unless pending["type"] == "documented_context" && Array(pending["targets"]).empty?

        targets = PendingQuestion.preceding_targets(publish(text, locale: locale), line, sources)
        return self if targets.empty?

        [ targets, targets.first(1) ].uniq.each do |kept|
          candidate = with(pending: pending.merge("targets" => kept))
          return candidate if episode.nil? ||
            ActiveEpisodeTurn.apply_next_step!(episode.fork, candidate, correlation_id.to_s, compact_history: false).nil?
        end
        self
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
      @diagnosis = diagnosis
      @episode = episode.is_a?(ActiveEpisode) ? episode : ActiveEpisode.parse(episode)
      evidence = self.class.indexed_evidence(@episode, @cid, @photo_context)
      @offer = self.class.offer(episode: @episode, outcome: outcome, diagnosis: diagnosis, evidence: evidence)
    end

    def self.offer(episode:, outcome:, diagnosis:, evidence: nil)
      episode = episode.is_a?(ActiveEpisode) ? episode : ActiveEpisode.parse(episode)
      required = AnswerContract.required_checks(episode)
      active = required.find { |check| check["question_id"] == episode.pending_question&.dig("id") }
      previous = outcome&.required&.find { |check| check["text"].present? }
      if outcome&.perception_move.in?(%w[review_answer review_check]) && active
        return { actions: [ "repetir" ], required: required, active: active, review_answer: true }
      end
      if diagnosis&.trial_complete? && required.none? { |check| check["purpose"] == "safety" } &&
          !unavailable_reference?(outcome)
        return { actions: [ "cerrar" ], required: required, trial_complete: true }
      end
      verification = diagnosis&.verification_question
      unbound = outcome&.pending_reply_unbound && active
      if verification || unbound
        diagnostic_only = required.empty? || (required.one? && active&.dig("purpose") == "diagnostic")
        if diagnostic_only && diagnosis&.cleared_in_test? && outcome
          trial = episode.checks.find do |row|
            row.values_at("correlation_id", "status") == [ outcome.correlation_id, "done" ] &&
              [ diagnosis.symptom, diagnosis.test ].include?(row["result"])
          end
          if trial || verification
            return { actions: [], required: required, active: active, review_reported_trial: true, trial_result: trial&.dig("result") }
          end
        end
        fresh_check = outcome && episode.checks.any? do |check|
          check.values_at("correlation_id", "status") == [ outcome.correlation_id, "done" ] && check["result"].present?
        end
        if unbound && (!diagnostic_only || evidence.blank? || !fresh_check)
          return { actions: [ "repetir" ], required: required, active: active, pending_reply_unbound: true }
        end
      end
      trial_cid = episode.pending_question&.dig("trial_cid")
      if required.empty? && trial_cid && diagnosis&.status != "persists" &&
          outcome&.active&.any? { |part| part.state == "complete" && part.settled_this_turn && part.source != "photo" } &&
          episode.checks.any? { |row| row.values_at("correlation_id", "status") == [ trial_cid, "done" ] }
        return { actions: [ "cerrar" ], required: required, trial_complete: true }
      end
      unobserved_detail = diagnosis&.cleared_in_test? && episode.pending_question&.dig("purpose") == "diagnostic" &&
        outcome&.unverified&.any? { |row| row.kind == "not_done" && row.correlation_id == outcome.correlation_id }
      auxiliary_unverified = unobserved_detail && outcome.active.any? { |part| part.state == "complete" && part.settled_this_turn }
      retired_after_test = diagnosis&.cleared_in_test? && outcome&.retired_this_turn?
      if required.empty? && retired_after_test && outcome.next_question&.first&.state == "obsolete"
        return { actions: [ "nueva" ], required: required, trial_gap: true }
      end
      if required.empty? && (auxiliary_unverified || retired_after_test)
        return { actions: [ "cerrar" ], required: required, verification_complete: true, retired_after_test: retired_after_test }
      end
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
      partial_verification = unobserved_detail && outcome.active.any? { |part| part.state == "partial" }
      actions << "cerrar" if !partial_verification && closable?(diagnosis, required, outcome)

      settled_diagnostic = required.empty? && episode.pending_question&.dig("purpose") == "diagnostic" &&
        outcome&.active&.any? { |part| part.state == "complete" && part.settled_this_turn }
      answered_test = settled_diagnostic && diagnosis&.cleared_in_test?
      { actions: actions, defer: defer, required: required, active: active, previous: previous, answered_test: answered_test,
        settled_diagnostic: settled_diagnostic, pending_reply_unbound: unbound.present?,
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

    def call(field, prose: false)
      if @offer[:review_answer]
        decision = repeat
        record_decision(field, decision, nil)
        return decision
      end
      if @offer[:review_reported_trial]
        trial = @offer[:trial_result]
        check = @offer[:active]
        evidence = located(trial) if trial && check
        if evidence&.dig("src") == "technician" && check["asked_cid"].present? && !AnswerContract.deferred?(@episode, check["part_id"])
          deferral = check.slice("question_id", "part_id", "asked_cid")
            .merge(evidence, "why" => I18n.t("rag.reported_trial_deferral", locale: @locale))
        end
        question = field_clarification(@diagnosis.verification_question)
        if trial && (deferral || @offer[:required].empty?) && question &&
            !FollowupQuestion.rejection(question, @sources, @texts, @episode, @outcome,
            @unconfirmed_reference, check_continuity: false)
          pending = PendingQuestion.from_publication(question.question, sources: @sources, locale: @locale)
          if pending
            pending.merge!("purpose" => "diagnostic", "trial_cid" => @cid, "trial_ambiguity" => @diagnosis.verification_span)
            candidate = Decision.new(:new, pending, question.question, deferral, "reported_trial_gap")
            decision = candidate if ActiveEpisodeTurn.apply_next_step!(@episode.fork, candidate, @cid).nil?
          end
        end
        decision ||= Decision.new(:hold, nil, nil, deferral, "unbound_reported_trial")
        record_decision(field, decision, decision.reason)
        return decision
      end
      if @offer[:pending_reply_unbound]
        if field&.evidence.present? && field.origin == "terreno" && field.action == "nueva"
          proposal, reason = proposed(field)
          decision = proposal if proposal&.deferral&.dig("src") == "technician"
        end
        decision ||= repeat("pending_reply_unbound")
        record_decision(field, decision, reason || decision.reason)
        return decision
      end
      if (decision = reconcile_prior_test)
        record_decision(field, decision, nil)
        return decision
      end
      if @offer[:trial_complete]
        decision = close("reported_trial_complete")
        record_decision(field, decision, nil)
        return decision
      end
      if @offer[:verification_complete]
        reason = "retired_after_test" if @offer[:retired_after_test]
        decision = close(reason)
        record_decision(field, decision, (reason || "verification_complete" if field && field.action != "cerrar"))
        return decision
      end

      if @outcome&.intervention_blocked? && !@offer[:answered_test]
        decision = blocked_intervention(field)
        record_decision(field, decision, decision.reason)
        return decision
      end

      if @offer[:trial_gap]
        decision = interpreted_clarification
        if decision
          decision = decision.with(pending: decision.pending.merge("trial_cid" => @cid), reason: "reported_trial_gap")
          decision = nil if ActiveEpisodeTurn.apply_next_step!(@episode.fork, decision, @cid)
        end
        decision ||= Decision.new(:hold, nil, nil, nil, "reported_trial_gap")
        record_decision(field, decision, ("invalid_trial_clarification" if decision.action == :hold))
        return decision
      end

      decision, reason = proposed(field)
      if reason == "not_one_question" && @offer[:settled_diagnostic] && field.action == "nueva" &&
          field.purpose == "diagnostico" && field.origin == "terreno" && field.numbers.empty?
        ending = field.question.each_char.find { |char| char == "?" || char == "？" }
        first = field.question.partition(ending).first + ending if ending
        decision, reason = proposed(field.with(question: first)) if first&.start_with?("¿")
      end
      documented_step = decision&.action == :new && field&.numbers.present?
      if @offer[:answered_test] && !documented_step && field&.action != "cerrar"
        decision = close("answered_test")
        record_decision(field, decision, decision.reason)
        return decision
      end

      preserve_documented_step = documented_step && (!@offer[:settled_diagnostic] || decision.pending["purpose"] == "safety")
      clarification = interpreted_clarification unless preserve_documented_step
      selected = clarification || decision
      if selected && (selected.line.present? || selected.deferral)
        record_decision(field, selected, (reason unless clarification))
        return selected
      end

      replaced = replace_open_instruction(field, reason, prose)
      if replaced
        record_decision(field, replaced, nil)
        return replaced
      end

      if equipment_first?
        chosen = equipment_decision
        record_decision(field, chosen, chosen.reason)
        return chosen
      end

      decision ||= fallback(reason)
      record_decision(field, decision, reason)
      decision
    end

    # A check the technician has not settled. Without one, the next question
    # does not replace anything.
    def open_check?
      @offer[:required].present?
    end

    def record_decision(field, decision, reason)
      return unless ValidationCapture.active?

      ValidationCapture.record(
        "companion_followup", "correlation_id" => @cid, "question" => field&.question, "accepted" => reason.nil?, "reason" => reason,
        "action" => decision.action.to_s, "selected_question" => decision.line,
        "dropped_body_questions" => field&.dropped_body_questions,
        "deferral_sources" => (recorded_sources(field) if decision.deferral&.dig("src") == "manual")
      )
    end

    def self.closable?(diagnosis, required, outcome = nil)
      return false unless diagnosis&.cleared_in_test?
      return false if unavailable_reference?(outcome)

      required.none? { |check| check["purpose"] == "safety" }
    end

    # Unknown means the requested source was not available. The comparison
    # that still needs it is not a completed test, for any manual.
    def self.unavailable_reference?(outcome)
      outcome&.unverified&.any? { |row| row.kind == "unknown" }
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

    # A grounded field-evidence gap takes precedence over the generated
    # draft, including any unverified claims in its prose.
    def blocked_intervention(field)
      if field&.evidence && field.why.present? && field.numbers.empty? && !FollowupQuestion.operation?(field.question.to_s, @texts)
        alternative, = proposed(field)
        decision = alternative if alternative&.action == :new && alternative.deferral && alternative.pending["purpose"] == "diagnostic"
      end
      decision ||= interpreted_clarification(blocking_only: true)
      decision ||= @offer[:required].any? ? repeat : Decision.new(:none, nil, nil, nil, nil)
      unavailable = @outcome.active.any? { |part| part.state == "unknown" && @outcome.blocks_intervention?(part) }
      decision.with(intervention_blocked: true, reference_unavailable: unavailable, reason: "intervention_blocked")
    end

    # Narrow only the accepted part. Its answers and id survive the change
    # in wording. An obsolete or complete part leaves room for a new question.
    def interpreted_clarification(blocking_only: false)
      part, question = @outcome&.next_question(blocking_only: blocking_only)
      return unless part
      return if @offer[:required].any? { |row| row.values_at("question_id", "part_id", "purpose") != [ part.question_id, part.part_id, "diagnostic" ] }

      field = field_clarification(question, field_only: blocking_only)
      return unless field
      # Naming an accessible source can repeat every word in the question without providing its value.
      return new_check(field, check_current_answer: part.state != "unknown").first unless part.state == "partial"

      current = @episode.pending_question
      return unless current&.dig("id") == part.question_id && field.question != current["question"]
      return if FollowupQuestion.rejection(field, @sources, @texts, @episode, @outcome, @unconfirmed_reference, check_continuity: false)

      pending = current.except("shown").merge("question" => field.question, "targets" => [])
      pending["parts"] = current.fetch("parts").map do |row|
        row["id"] == part.part_id ? row.merge("text" => field.question) : row
      end
      decision = Decision.new(:new, pending, field.question, nil, nil)
      decision if ActiveEpisodeTurn.apply_next_step!(@episode.fork, decision, @cid).nil?
    end

    def field_clarification(question, field_only: true)
      return unless question.present? && question.exclude?("<") && question.exclude?(">")

      field = FollowupQuestion.extract(%(<seguimiento accion="nueva" finalidad="diagnostico" origen="terreno">#{question}</seguimiento>))
      return unless field&.well_formed && field.question.present?
      return if field_only && field.numbers.any?
      return if FollowupQuestion.operation?(field.question, @texts)

      field
    end

    def reconcile_prior_test
      test = @diagnosis&.prior_test
      return unless test && test.relation != "before"
      return if @offer[:required].any? { |check| check.values_at("purpose", "part_id") != [ "diagnostic", test.part_id ] }

      state = test.relation == "after" ? "complete" : "partial"
      return unless @outcome&.active&.any? { |part| part.part_id == test.part_id && part.state == state }

      decision = if test.relation == "after"
        close.with(prior_test: test)
      else
        line = I18n.t("rag.prior_test_timing", locale: @locale)
        pending = @episode.pending_question.merge("question" => line, "test_reply" => test.reply_id, "targets" => [])
        pending["parts"] = pending.fetch("parts").map { |part| part["id"] == test.part_id ? part.merge("text" => line) : part }
        Decision.new(:new, pending.except("why", "shown"), line, nil, nil, test)
      end
      decision if ActiveEpisodeTurn.apply_next_step!(@episode.fork, decision, @cid).nil?
    end

    def proposed(field)
      return [ nil, "malformed_followup" ] if field && !field.well_formed

      case field&.action
      when "cerrar"
        return [ nil, "closure_not_supported" ] unless field.question.nil? && @offer[:actions].include?("cerrar")

        error = ActiveEpisodeTurn.apply_next_step!(@episode.fork, close, @cid)
        return [ nil, error ] if error

        [ close, nil ]
      when "repetir"
        return [ repeat, nil ] if @offer[:actions].include?("repetir")

        [ nil, "no_open_check" ]
      when "nueva"
        return [ nil, "branch_span" ] unless branch_question?(field)

        new_check(field)
      else
        [ nil, field ? "invalid_action" : "missing_followup" ]
      end
    end

    def equipment_first?
      return false if DiagnosticFrame.equipment_known?(@episode)

      frame = @episode.frame
      frame.is_a?(Hash) && Array(frame["cands"]).size > 1
    end

    def equipment_decision
      slot = %w[manufacturer model controller].find { |key| @episode.fact(key)&.dig("status") != "known" }
      current = @episode.pending_question
      if current.is_a?(Hash) && current["type"] == slot
        line = current["question"].presence || equipment_line(slot)
        return Decision.new(:repeat, current, line, nil, nil)
      end

      pending = { "type" => slot, "question" => equipment_line(slot) }
      decision = Decision.new(:new, pending, pending["question"], nil, nil)
      error = ActiveEpisodeTurn.apply_next_step!(@episode.fork, decision, @cid)
      return Decision.new(:repeat, current, current&.dig("question"), nil, error) if error && current.is_a?(Hash)

      error ? Decision.new(:none, nil, nil, nil, error) : decision
    end

    def equipment_line(slot)
      key = {
        "manufacturer" => "rag.manufacturer_label_question",
        "model" => "rag.model_label_question",
        "controller" => "rag.controller_label_question"
      }[slot]
      I18n.t(key, locale: @locale)
    end

    def branch_question?(field)
      branches = Array(@episode.frame.is_a?(Hash) ? @episode.frame["branches"] : nil)
      open = branches.select { |row| row.is_a?(Hash) && row["status"] == "open" }
      return true if open.empty?

      spans = open.filter_map { |row| DiagnosticFrame.stored_span(@episode, @sources, row) }
      return true if spans.empty?

      question = DiagnosticFrame.collapse(field.question.to_s)
      spans.any? { |span| question.include?(span) }
    end

    def new_check(field, check_current_answer: true)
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
                                          check_continuity: false, check_current_answer: check_current_answer)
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
      # The deferral already passed the evidence and safety checks. If the
      # replacement cannot be stored, apply only the deferral and ask nothing.
      if error == "pending_overflow" && deferral
        return [ Decision.new(:none, nil, nil, deferral, error), error ]
      end

      error ? [ nil, error ] : [ decision, nil ]
    end

    def backing(field)
      why = field.reason_for_switch
      return unless why.present? && why.length <= PendingQuestion::MAX_WHY_CHARS
      return indexed_backing(field) if field.evidence.present?

      manual_backing(field)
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

    def located(fragment)
      message = @texts.first.to_s
      span = TurnPerception.locate(fragment, message)
      if span["status"] == "quote_not_literal"
        # The episode stores squished observations. Recover the actual span
        # so the ledger still points into the admitted message.
        folded = TurnPerception.orthographic_fold(fragment).squish
        matches = TurnSpans.new(message).to_prompt.select do |row|
          TurnPerception.orthographic_fold(row.fetch("text")).squish == folded
        end
        span = TurnPerception.locate(matches.first.fetch("text"), message) if matches.one?
      end
      if span["status"] == "located"
        return { "src" => "technician", "a" => span.fetch("start"), "b" => span.fetch("end") }
      end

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

    # The prose asked for the result of an action while another check was
    # still open, or the episode was already over its byte budget. The
    # published question is that result, and it is the pending that is saved.
    # A safety check is not replaced.
    def replace_open_instruction(field, reason, prose)
      return unless prose
      return unless field&.well_formed && field.action == "nueva" && field.question.present?
      return unless %w[pending_check_unresolved pending_overflow].include?(reason)

      current = @episode.pending_question
      return unless current.is_a?(Hash)
      return if current["purpose"] == "safety"
      return if field.question.to_s.squish == current["question"].to_s.squish

      saved = {
        question: current.deep_dup, fact: @episode.pending_fact,
        replies: @episode.replies.deep_dup, seq: @episode.id_seq.deep_dup, qc: @episode.qc
      }
      previous_offer = @offer
      @episode.clear_pending!
      refresh_offer
      decision, rejection = proposed(field)
      restore_pending(saved)
      @offer = previous_offer
      decision if decision && rejection.nil? && decision.line.present?
    end

    def refresh_offer
      evidence = self.class.indexed_evidence(@episode, @cid, @photo_context)
      @offer = self.class.offer(episode: @episode, outcome: @outcome, diagnosis: @diagnosis, evidence: evidence)
    end

    def restore_pending(saved)
      @episode.pending_question = saved[:question]
      @episode.pending_fact = saved[:fact]
      @episode.replies = saved[:replies]
      @episode.id_seq = saved[:seq]
      @episode.qc = saved[:qc]
    end

    # A declined diagnostic question can be removed without closing the case.
    def settled_decision(reason)
      return close(reason) if answered_in_observations?
      return unless declined_pending? && @offer[:required].empty?

      @offer[:actions].include?("cerrar") ? close(reason) : Decision.new(:none, nil, nil, nil, reason)
    end

    def declined_pending?
      question = @episode.pending_question
      return false unless question.is_a?(Hash)
      return false if question["purpose"] == "safety"

      parts = Array(question["parts"]).select { |part| part.is_a?(Hash) && part["role"] != "declared" }
      parts.any? && parts.all? { |part| AnswerContract.part_state(@episode, part["id"]) == "unknown" }
    end

    def answered_in_observations?
      question = @episode.pending_question
      text = question.is_a?(Hash) ? question["question"].to_s.squish : ""
      return false if text.blank? || question["purpose"] == "safety"

      @episode.observations.any? do |row|
        answers = row["answers"]
        answers.is_a?(Hash) && answers["q"].to_s.squish == text && %w[yes no].include?(answers["r"].to_s)
      end
    end

    def fallback(reason)
      settled = settled_decision(reason)
      return settled if settled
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
