# frozen_string_literal: true

module Rag
  # One classification of a technician turn against the active episode.
  # Rules run in Anexo B order. The first match wins. Nothing here is persisted.
  class ActiveEpisodeTurn
    Result = Data.define(:decision, :reason, :state, :composed, :fields_changed, :understanding)

    MANUFACTURERS = [
      "fuji yida", "thyssenkrupp", "thyssen", "tke", "otis", "kone", "schindler",
      "mitsubishi", "orona", "hyundai", "fermator", "blt", "elemont"
    ].freeze

    # A trailing "+" belongs to the written designator. VF5 is not VF5+.
    DESIGNATOR_RE = /(?<![\p{L}\d])[\p{L}\d][\p{L}\d\-]{1,29}\+?(?![\p{L}\d])/
    RESET_RE = /\b(nueva falla|otra falla|otro equipo|otro ascensor|otra maquina|cambio de equipo|new fault|another (unit|elevator|lift))\b/
    CORRECTION_RE = /\b(no es|no era|me equivoque|en realidad|corrijo|perdon es|not a|actually)\b/
    SUBJECT_RE = /\b(revisando|estoy en|estoy con|tengo|equipo|ascensor|elevador|es un|es una|checking)\b/
    FOLLOWUP_RE = /\b(la misma|el mismo|lo mismo|esa|ese|eso|esta|este|esto|ahi|same|that|this|it)\b/
    FOLLOWUP_START_RE = /\A(y|and|pero|sigue|ahora|tambien|still)\b/
    STRONG_ANAPHORA_RE = /\b(?:la misma|el mismo|lo mismo)\b/
    WEAK_DEICTIC_RE = /\b(?:esta|este)\b/
    UNKNOWN_RE = /\bno (lo )?(se|sabemos|tengo)\b/
    SEEK_RE = /\bbusca con eso\b|\bbusca igual\b/
    BRAND_WORD_RE = /\b(marca|fabricante|brand|manufacturer)\b/
    MODEL_WORD_RE = /\b(modelo|model)\b/
    MODEL_VALUE_RE = /\b(?:modelo|model)\s*(?:es\s*)?:?\s*([A-Za-z0-9][A-Za-z0-9\-]{1,20})\b/
    # Explicit "modelo es X" is already a strong signal. Mixed-case names such
    # as MonoSpace fail KbDocumentResolver.specific_token? (no digit, not
    # all-caps). That gate stays for loose designators; this list only rejects
    # function words the model regex can still capture.
    MODEL_DECLARATION_STOPWORDS = %w[
      no si un una el la los las es de del que como para por con
      este esta eso esa the and not for with this that what how
    ].freeze
    ABSENT_CODE_RE = /\bno (muestra|marca|aparece|hay|tiene)\b.*\bcodigo\b|\bsin codigo\b|\bningun codigo\b|\bno code\b/
    KNOWN_CODE_RE = /\b(codigo|error|code)\s+(n\s+)?([a-z]?\d{1,4}[a-z]?)\b/
    MEASUREMENT_RE = /\b(lo medi|yo medi|medimos|medicion|medi)\b/
    DEICTIC_RE = /\b(esa|ese|eso|esta|este|esto|that|this)\s+(placa|foto|imagen|plate|photo)\b/
    NO_PLATE_RE = /\bno se ve\b|\bno tiene placa\b/
    CODE_WORD_RE = /\b(codigo|code|error)\b/
    FILLER = %w[es un una no si].freeze
    RESOLVED = %w[known unknown_confirmed absent_confirmed].freeze
    FROM_STATE = Object.new

    # "+" stays with the token that was written. "VF5" does not match "VF5+".
    def self.written_token?(text, token)
      text.to_s.match?(/(?<![[:alnum:]])#{Regexp.escape(token)}(?![[:alnum:]+])/)
    end

    def self.call(state:, text:, role: "user", now: Time.current, selection_turn: false, pending_fact: FROM_STATE,
                  correlation_id: nil, channel: "web", enabled: nil, shared: nil, prior_user_turns: [],
                  analysis: nil, account: nil, attribution: nil, focus_count: 0)
      new(
        state: state,
        text: text.to_s,
        role: role.to_s,
        now: now,
        selection_turn: selection_turn,
        pending_fact: pending_fact,
        correlation_id: correlation_id,
        channel: channel.to_s,
        enabled: enabled.nil? ? FieldCompanionEpisodeFlag.enabled? : enabled,
        shared: shared.nil? ? SharedSession::ENABLED : shared,
        prior_user_turns: prior_user_turns,
        analysis: analysis,
        account: account,
        attribution: attribution,
        focus_count: focus_count
      ).call
    end

    # pending_fact from the assistant reply, using the full text before truncation.
    def self.apply_assistant(state:, text:, now: Time.current, correlation_id: nil, pending_question: nil, next_step: nil)
      episode = coerce_episode(state, now)
      return skipped_result(episode) if episode.blank?

      DiagnosticFrame.keep!(episode)
      before = episode.fork
      reason = write_pending!(episode, text.to_s, correlation_id:, pending_question:, next_step:)
      episode.touch!(now)
      Result.new(
        decision: :assistant,
        reason: reason,
        state: episode.to_h,
        composed: nil,
        fields_changed: changed_fields(before, episode),
        understanding: nil
      )
    end

    def self.coerce_episode(state, now)
      case state
      when ActiveEpisode then state
      else ActiveEpisode.parse(state, now: now)
      end
    end

    def self.skipped_result(episode)
      Result.new(decision: :skipped, reason: episode.reason, state: episode.to_h, composed: nil, fields_changed: [], understanding: nil)
    end

    def self.write_pending!(episode, text, correlation_id:, pending_question: nil, next_step: nil)
      return apply_next_step!(episode, next_step, correlation_id) if next_step

      question = PendingQuestion.coerce_stored(pending_question)
      return install_pending!(episode, question, correlation_id) if question
      if HaikuQueryAnalysisFlag.owner?
        if episode.pending_question&.dig("purpose").nil? &&
            (AnswerContract.completed_pending?(episode) || superseded_pending?(episode, text, correlation_id))
          episode.clear_pending!
        end
        return nil
      end

      episode.clear_pending!
      subjects = text.scan(/[^?]+\?/).filter_map { |sentence| pending_subject(FollowupQueryRewriter.normalize_label(sentence)) }
      return nil unless subjects.size == 1

      subject = subjects.first
      if RESOLVED.include?(episode.fact(subject)&.dig("status"))
        return "assistant_repeated_question"
      end

      episode.pending_fact = { "subject" => subject, "correlation_id" => correlation_id.to_s }
      nil
    end

    # Stage 1. A pending that no part of was answered, or only in part, that
    # this publication does not show, while the technician reported a test
    # result this turn. A part answered in full closes it elsewhere. A turn
    # that only asked something leaves it alone: the technician may answer it next.
    def self.superseded_pending?(episode, text, correlation_id)
      return false unless AnswerContract.active?(episode) && correlation_id.present?

      question = episode.pending_question
      return false unless question.is_a?(Hash) && question["type"] == "documented_context"

      parts = Array(question["parts"]).select { |part| part.is_a?(Hash) && part["role"] != "declared" }
      return false unless parts.any? && parts.all? { |part| [ nil, "partial" ].include?(AnswerContract.part_state(episode, part["id"])) }
      return false if [ question["question"], question.dig("shown", "question") ].compact_blank.any? { |shown| text.include?(shown) }

      # Only a reported test result moves the case on. A plain reading or a
      # clarification leaves the question owed.
      cid = correlation_id.to_s
      Array(episode.checks).any? { |row| row.is_a?(Hash) && row["correlation_id"] == cid }
    end

    def self.apply_next_step!(episode, decision, correlation_id, compact_history: true)
      return if decision.action == :hold && !decision.deferral

      unless decision.pending
        if decision.closes? && decision.prior_test
          return close_confirmed_test!(episode, decision.prior_test, correlation_id)
        end
        if decision.deferral
          error = AnswerContract.defer!(episode, decision.deferral, correlation_id)
          return error if error
        end
        if decision.closes?
          error = AnswerContract.release_cleared!(episode, correlation_id)
          return error if error
        end
        episode.clear_pending!
        return
      end

      working = episode.fork
      if decision.deferral
        error = AnswerContract.defer!(working, decision.deferral, correlation_id)
        return error if error
      end
      new_check = decision.action == :new && decision.pending["type"] == "documented_context" &&
        (Array(decision.pending["targets"]).empty? || decision.line.to_s.match?(FollowupQuestion::CITATION))
      error = install_pending!(working, decision.pending.deep_dup, correlation_id, decided: true,
                               compact_history: compact_history && (decision.deferral.present? || new_check),
                               compact_context: compact_history && new_check)
      return error if error
      # A documented check needs its part. A fact question, such as the
      # equipment label, has no parts and is still a complete question.
      pending = working.pending_question
      return "id_limit" if decision.action == :new && AnswerContract.active?(working) &&
        pending&.dig("type") == "documented_context" && pending&.dig("parts").blank?

      episode.pending_question = working.pending_question
      episode.pending_fact = working.pending_fact
      episode.id_seq = working.id_seq
      episode.replies = working.replies
      nil
    end

    def self.close_confirmed_test!(episode, test, correlation_id)
      candidate = PriorDiagnosticTest.candidate(episode)
      return "unbound_prior_test" unless candidate&.values_at("reply_id", "part_id") == [ test.reply_id, test.part_id ]
      return "pending_check_unresolved" if AnswerContract.required_checks(episode).any?
      current = AnswerContract.current_replies(episode, test.part_id)
      return "unbound_prior_test" unless current.one? && current.first.values_at("state", "cid") == [ "complete", correlation_id ]

      working = episode.fork
      reply = working.replies.find { |row| row["id"] == test.reply_id }
      reply.except!("src", "why")
      reply.merge!("state" => "complete", "verified_cid" => correlation_id)
      reply["unverified"] = test.unverified if test.unverified.any?
      working.clear_pending!
      return "budget" if ActiveEpisode.budget_refused?(working.serial_hash.compact.except("excerpts"))

      episode.replies = working.replies
      episode.clear_pending!
      nil
    end

    def self.install_pending!(episode, question, correlation_id, decided: false, compact_history: false,
                              compact_context: false)
      previous_question = episode.pending_question
      if !decided && DeclaredUnverified.repeated_question?(question["question"], episode)
        episode.clear_pending!
        ValidationCapture.record("companion_declared_unverified", "question" => question["question"], "stage" => "persistence") if ValidationCapture.active?
        return "pending_declared_unverified"
      end

      previous_fact = episode.pending_fact
      previous_qc = episode.qc
      previous_seq = episode.id_seq.deep_dup
      episode.clear_pending!
      if question["purpose"] && correlation_id.present?
        question = question.merge("asked_cid" => correlation_id.to_s)
      end
      episode.pending_question = question
      AnswerContract.stamp!(episode) if question["type"] == "documented_context"
      if PendingQuestion::FACT_TYPES.include?(question["type"])
        episode.pending_fact = { "subject" => question["type"], "correlation_id" => correlation_id.to_s }
      end
      payload = episode.serial_hash
      payload.compact!
      return nil unless ActiveEpisode.budget_refused?(payload)

      # A question already shown to the technician takes precedence over
      # excerpts the normal serializer can reconstruct from message history.
      # Any question this turn published, the controller label included, is
      # kept when dropping excerpts still leaves it inside the budget.
      if AnswerContract.active?(episode)
        bounded = payload.except("excerpts")
        return nil unless ActiveEpisode.budget_refused?(bounded)
        if compact_context
          bounded = ActiveEpisode.compact_work_payload(bounded)
          return nil unless ActiveEpisode.budget_refused?(bounded)
        end
        if compact_history &&
            AnswerContract.make_room_for_pending!(episode, bounded, previous_question, correlation_id)
          return nil
        end
        if compact_context && episode.pending_question["why"].present?
          # The rationale is advisory context. Keep the published wording,
          # purpose and source even when the rationale would crowd them out.
          smaller_question = episode.pending_question.except("why")
          without_rationale = bounded.merge("pending_question" => PendingQuestion.storage_form(smaller_question))
          if !ActiveEpisode.budget_refused?(without_rationale) ||
              AnswerContract.make_room_for_pending!(episode, without_rationale, previous_question, correlation_id)
            episode.pending_question = smaller_question
            return nil
          end
        end
      end

      # The episode was already over the budget before this question. Keeping
      # the question the turn is publishing is the pending the technician
      # sees. A question that is itself what overflows a fitting episode is
      # still refused. An undecided write that does not fit restores the previous one.
      bare = payload.except("excerpts")
      bare["pending_question"] = nil
      bare["pending_fact"] = nil
      bare.compact!
      return nil if decided && ActiveEpisode.budget_refused?(ActiveEpisode.compact_work_payload(bare))

      episode.pending_question = previous_question
      episode.pending_fact = previous_fact
      episode.qc = previous_qc
      episode.id_seq = previous_seq
      Rails.logger.info("[companion] pending_overflow")
      "pending_overflow"
    end

    def self.pending_subject(normalized)
      return "manufacturer" if BRAND_WORD_RE.match?(normalized)
      return "model" if MODEL_WORD_RE.match?(normalized)
      return "controller" if normalized.match?(/\b(controlador|controller)\b/)
      return "fault_code" if CODE_WORD_RE.match?(normalized)

      nil
    end

    def self.changed_fields(before, after)
      left = before.to_h
      right = after.to_h
      changed = []
      changed << "episode_id" if left["episode_id"] != right["episode_id"]
      changed << "goal" if left["goal"] != right["goal"]
      ActiveEpisode::FACT_KEYS.each do |key|
        changed << key if left.dig("facts", key) != right.dig("facts", key)
      end
      changed << "identifiers" if left["identifiers"] != right["identifiers"]
      changed << "pending_fact" if left["pending_fact"] != right["pending_fact"]
      changed << "pending_question" if left["pending_question"] != right["pending_question"]
      changed << "active_photo" if left["active_photo"] != right["active_photo"]
      changed << "conflicts" if left["conflicts"] != right["conflicts"]
      changed << "prior_faults" if left["prior_faults"] != right["prior_faults"]
      changed << "observations" if left["observations"] != right["observations"]
      changed
    end

    def initialize(state:, text:, role:, now:, selection_turn:, pending_fact:, correlation_id:, channel:, enabled:, shared:, prior_user_turns: [], analysis: nil, account: nil, attribution: nil, focus_count: 0)
      @raw_state = state
      @text = text
      @role = role
      @now = now
      @selection_turn = selection_turn
      @pending_override = pending_fact
      @correlation_id = correlation_id
      @channel = channel
      @enabled = enabled
      @shared = shared
      @prior_user_turns = Array(prior_user_turns)
      @analysis = analysis
      @account = account
      @attribution = attribution
      @focus_count = focus_count.to_i
      @normalized = FollowupQueryRewriter.normalize_label(text)
      @words = @normalized.split
      @measurement = false
      @unbound = false
      @budget = false
      @deictic = false
    end

    def call
      episode = self.class.coerce_episode(@raw_state, @now)
      apply_pending_override(episode)
      reason = skip_reason
      return result(:skipped, reason, episode, episode) if reason

      invalid = episode.reason == "invalid_state"
      current = episode.presence || ActiveEpisode.new
      return open_episode(:new_episode, current, goal: :when_substantive) if reset_explicit?

      if current.blank?
        if substantive? || (names_equipment? && @words.size >= 6) || typed_catalog_designator? || bare_field_identifier?
          return open_episode(:opened, current, goal: :always)
        end

        return result(:no_episode, (invalid ? "invalid_state" : nil), ActiveEpisode.new, ActiveEpisode.new)
      end

      owned = apply_owned_slice(current)
      return owned if owned

      # A self-contained question naming another catalog model leaves this episode.
      # Owned switch/correct already returned. A short follow-up does not reach this.
      return open_episode(:new_episode, current, goal: :always) if disjoint_catalog_equipment?(current)

      known = known_manufacturer(current)
      brands = find_brands
      other = other_brand(brands, known, current)

      if known && other && (correction? || brand_only?(other, known))
        return correct!(current, other)
      end
      if other && subject_brand?(other) && @words.size >= 6
        return open_episode(:new_episode, current, goal: :always)
      end
      # CG-D19 #D (medición 9, paso 5): «Ahora estoy revisando un KONE que no
      # nivela» after the brand was corrected to KONE is new work on the same
      # brand, not a clarification of the springs. The subject form decides,
      # exactly as it does for another brand.
      if known && brands == [ known ] && subject_brand?(known) && @words.size >= 6 && !correction?
        return open_episode(:new_episode, current, goal: :always)
      end
      if known && brands.any? { |brand| brand != known }
        return continue(current, :continued_mention, :no_brand, compose: elliptical?)
      end
      referent = technical_referent(current)
      return continue_with_referent(current, referent.text) if referent.resolved?
      return break_continuity(current) if referent.context_break?
      if referent.rejected?
        return continue(current, :continued_self_contained, :facts, compose: false, replace_goal: self_contained?, composed: :scope)
      end
      if elliptical?
        return continue(current, :continued_elliptical, :facts, compose: true)
      end

      continue(current, :continued_self_contained, :full, compose: false, replace_goal: true)
    end

    private

    def apply_pending_override(episode)
      return if @pending_override.equal?(FROM_STATE)
      return if episode.blank?

      episode.pending_fact = @pending_override
    end

    def skip_reason
      return "flag_off" unless @enabled
      return "non_web" unless @channel == "web"
      return "shared_session" if @shared
      return "selection_turn" if @selection_turn
      return "blank" if @text.strip.empty?
      return "not_user" unless @role == "user"

      nil
    end

    def apply_owned_slice(current)
      return nil unless Rag::HaikuQueryAnalysisFlag.conditional?

      perception = owned_perception(current)
      applied = owned_decision(current, perception)
      log_ownership(perception, applied)
      applied
    end

    def owned_perception(current)
      return @analysis if @analysis.is_a?(Rag::ConversationalTurnAnalysis)
      return :failed if @analysis == :failed

      @analysis = Rag::SemanticQueryAnalyzer.observe_ownership(
        turn: @text,
        episode: current.to_h,
        correlation_id: @correlation_id,
        attribution: @attribution
      ) || :failed
    end

    def owned_decision(current, perception)
      return fail_closed_shift(current) if perception == :failed && explicit_equipment_shift?(current)
      return nil unless perception.is_a?(Rag::ConversationalTurnAnalysis)
      return fail_closed_perception(current) if perception.relation == "unclear" && !continuity_followup?
      return nil unless %w[switch correct].include?(perception.relation)
      return fail_closed_perception(current) if perception.ambiguous
      return apply_switch(current, perception) if perception.relation == "switch" && literal_equipment?(perception)
      return apply_correct(current, perception) if perception.relation == "correct" && explicit_correction?

      nil
    end

    def fail_closed_shift(current)
      open_episode(:new_episode, current, goal: :always)
    end

    def fail_closed_perception(current)
      episode = current.fork
      episode.touch!(@now)
      episode.clear_fact!("model")
      episode.clear_fact!("manufacturer")
      if self_contained?
        episode.assign_goal!(@text, correlation_id: @correlation_id)
      else
        episode.clear_goal!
      end
      extract!(episode, :facts)
      finish(:continued_self_contained, current, episode, compose: false)
    end

    def apply_switch(current, perception)
      return fail_closed_perception(current) if unrecognized_equipment?(perception)
      return fail_closed_perception(current) if ambiguous_catalog_identity?(perception)

      episode = ActiveEpisode.open(correlation_id: @correlation_id, now: @now)
      episode.assign_goal!(@text, correlation_id: @correlation_id)
      extract!(episode, :full)
      write_catalog_identity!(episode, perception)
      finish(:new_episode, current, episode, compose: false)
    end

    def apply_correct(current, perception)
      # extract! stores a sole brand and leaves two brands empty. The unique
      # brand that is not the previous manufacturer is written after that, so
      # catalog identity cannot replace the literal.
      replacement = replacement_manufacturer(current)
      episode = current.fork
      episode.touch!(@now)
      episode.clear_fact!("model")
      episode.clear_fact!("manufacturer")
      extract!(episode, :full)
      write_replacement_manufacturer!(episode, replacement)
      write_catalog_identity!(episode, perception)
      if self_contained?
        episode.assign_goal!(@text, correlation_id: @correlation_id)
      else
        episode.clear_goal!
      end
      finish(:corrected, current, episode, compose: false)
    end

    # find_brands is the literal evidence. Haiku only chose relation=correct.
    # The previous manufacturer is excluded. Zero or several replacements stay unset.
    def replacement_manufacturer(episode)
      known = known_manufacturer(episode)
      candidates = find_brands.reject { |brand| brand == known }
      candidates.one? ? candidates.first : nil
    end

    def write_replacement_manufacturer!(episode, replacement)
      return if replacement.blank?

      episode.write_fact!(
        "manufacturer",
        status: "known",
        value: literal_phrase(replacement),
        source: "user",
        correlation_id: @correlation_id,
        at: @now.iso8601
      )
    end

    # A switch name with no catalog row and no manufacturer is not an identity.
    def unrecognized_equipment?(perception)
      return false unless @account
      return false if find_brands.any?

      spans = Array(perception.mentions).filter_map do |mention|
        next unless mention["role"] == "equipment"

        span = mention["span"].to_s
        span if span.present? && @text.downcase.include?(span.downcase)
      end
      return false if spans.empty?

      spans.all? { |span| KbDocumentResolver.resolve(span, account: @account).empty? }
    end

    def literal_equipment?(perception)
      Array(perception.mentions).any? do |mention|
        span = mention["span"].to_s
        span.present? && mention["role"] == "equipment" && @text.downcase.include?(span.downcase)
      end
    end

    # An elliptical next step with no named target stays on deterministic
    # continuity. "el otro" and a different equipment token stay fail-closed.
    def continuity_followup?
      return false unless elliptical?
      return false if @normalized.match?(/\botro\b/)
      return false if names_equipment?
      return false if @text.match?(/\b[A-Z][A-Za-z0-9-]{2,}\b/)

      true
    end

    def explicit_correction?
      correction? || MODEL_VALUE_RE.match?(@normalized) || find_brands.any?
    end

    def explicit_equipment_shift?(episode)
      known = known_manufacturer(episode)
      return true if other_brand(find_brands, known, episode)

      model = episode.fact("model")&.dig("value").to_s
      return false if model.blank?

      token = @text[/\b[A-Z][A-Za-z0-9-]{2,}\b/]
      token.present? && !token.casecmp?(model)
    end

    def ambiguous_catalog_identity?(perception)
      equipment_spans(perception).any? do |span|
        identity = catalog_identity_for(span)
        identity.is_a?(Hash) && identity["ambiguous"] == true
      end
    end

    def write_catalog_identity!(episode, perception)
      return unless @account

      equipment_spans(perception).each do |span|
        identity = catalog_identity_for(span)
        next unless identity.is_a?(Hash) && identity["model"].present?
        next if episode.fact("model")&.dig("status") == "known"

        episode.write_fact!(
          "model",
          status: "known",
          value: identity["model"],
          source: "user",
          correlation_id: @correlation_id,
          at: @now.iso8601
        )
        manufacturer = identity["manufacturer"]
        next if manufacturer.blank? || episode.fact("manufacturer")&.dig("status") == "known"

        episode.write_fact!(
          "manufacturer",
          status: "known",
          value: manufacturer,
          source: "user",
          correlation_id: @correlation_id,
          at: @now.iso8601
        )
      end
    end

    def equipment_spans(perception)
      Array(perception.mentions).filter_map do |mention|
        next unless mention["role"] == "equipment"

        span = mention["span"].to_s
        span if span.present? && @text.downcase.include?(span.downcase)
      end
    end

    def disjoint_catalog_equipment?(episode)
      return false unless FollowupQueryRewriter.explicit_question?(@text)
      return false unless @words.size >= 6
      return false if FOLLOWUP_START_RE.match?(@normalized) || correction?
      return false unless equipment_identity?(episode)

      disjoint_catalog_model(episode).present?
    end

    def equipment_identity?(episode)
      model = episode.fact("model")
      return true if model&.dig("status") == "known" && model["value"].present?

      episode.identifiers.any? { |item| item["source"] == "user" && item["value"].present? }
    end

    def disjoint_catalog_model(episode)
      @text.scan(KbDocumentResolver::TOKEN_RE).uniq.each do |token|
        next unless KbDocumentResolver.specific_token?(token)

        identity = catalog_identity_for(token)
        next unless identity.is_a?(Hash) && identity["ambiguous"] != true

        model = identity["model"].to_s
        label = FollowupQueryRewriter.normalize_label(model)
        next if label.blank?
        next if label == episode_model_label(episode)
        next if identifier_labels(episode).include?(label)
        next if goal_contains_label?(episode, label)

        return model
      end
      nil
    end

    def episode_model_label(episode)
      FollowupQueryRewriter.normalize_label(episode.fact("model")&.dig("value"))
    end

    def identifier_labels(episode)
      episode.identifiers.filter_map do |item|
        next unless item["source"] == "user"

        FollowupQueryRewriter.normalize_label(item["value"]).presence
      end
    end

    def goal_contains_label?(episode, label)
      goal = FollowupQueryRewriter.normalize_label(episode.goal&.dig("text"))
      return false if goal.blank? || label.blank?

      goal.match?(/\b#{Regexp.escape(label)}\b/)
    end

    def catalog_identity_for(span)
      return nil unless @account

      docs = Array(KbDocumentResolver.resolve_scoped(span, account: @account, limit: 20)).map do |item|
        item.respond_to?(:document) ? item.document : item
      end
      entries = docs.filter_map { |doc| Rag::DocumentIdentityCatalog.current.for_document(doc) }
      Rag::DocumentIdentityCatalog.consensus(entries, span)
    end

    def log_ownership(perception, applied)
      analysis = perception.is_a?(Rag::ConversationalTurnAnalysis) ? perception : nil
      relation = analysis&.relation
      ambiguous = analysis&.ambiguous
      eligible = analysis && ambiguous != true && relation != "unclear" && %w[switch correct].include?(relation)
      owned = eligible && applied&.decision == (relation == "switch" ? :new_episode : :corrected)
      Rails.logger.info({
        event: "haiku_ownership_slice",
        ownership_slice: "switch_correct",
        analysis_called: true,
        analysis_valid: !analysis.nil?,
        analysis_error: analysis.nil? ? (perception == :failed ? "failed" : "invalid") : nil,
        relation: relation,
        ambiguous: ambiguous,
        ownership_eligible: eligible,
        ownership_applied: owned
      }.to_json)
    end

    def reset_explicit?
      RESET_RE.match?(@normalized)
    end

    def correction?
      CORRECTION_RE.match?(@normalized)
    end

    def followup_marker?
      FOLLOWUP_RE.match?(@normalized) || FOLLOWUP_START_RE.match?(@normalized)
    end

    def find_brands
      MANUFACTURERS.select { |brand| @normalized.match?(/\b#{Regexp.escape(brand)}\b/) }
    end

    def other_brand(brands, known, episode)
      candidates = if known
        brands.reject { |brand| brand == known }
      elsif episode.pending_fact&.dig("subject") != "manufacturer"
        brands
      else
        []
      end
      candidates.size == 1 ? candidates.first : nil
    end

    def subject_brand?(brand)
      brand_re = /\b#{Regexp.escape(brand)}\b/
      offset = 0
      while (match = SUBJECT_RE.match(@normalized, offset))
        tail = @normalized[match.end(0)..]
        found = tail.match(brand_re)
        return true if found && tail[0...found.begin(0)].split.size <= 3

        offset = match.end(0)
      end
      false
    end

    def brand_only?(other, known)
      stripped = @normalized.dup
      [ known, other ].compact.each { |brand| stripped = stripped.gsub(/\b#{Regexp.escape(brand)}\b/, " ") }
      leftover = stripped.split.reject { |word| FILLER.include?(word) }
      leftover.empty? || correction?
    end

    def designators
      @designators ||= @text.scan(DESIGNATOR_RE).uniq.select { |token| KbDocumentResolver.specific_token?(token) }
    end

    def names_equipment?
      find_brands.any? || designators.any?
    end

    def typed_catalog_designator?
      @text.scan(DESIGNATOR_RE).any? { |token|
        Rag::DocumentIdentityCatalog.current.resolve_designator(token).type.present?
      }
    end

    def bare_field_identifier?
      Rag::TechnicalUnderstanding.call(text: @text, episode: ActiveEpisode.new, focus_count: @focus_count).bare_identifier.present?
    end

    # A question with its own object is self-contained unless a strong
    # follow-up wins. "esta"/"este" (including normalized "está") yield only
    # then, and not when the raw turn is safety-critical. "eso" and the rest
    # of FOLLOWUP_RE stay follow-ups. Short turns still use followup_marker?.
    def self_contained?
      return @self_contained if defined?(@self_contained)

      @self_contained = own_objective_question? && !followup_blocks_own_objective?
    end

    def own_objective_question?
      FollowupQueryRewriter.explicit_question?(@text) &&
        (names_equipment? || @words.size >= 6)
    end

    def followup_blocks_own_objective?
      return true if strong_followup?
      return false unless followup_marker?
      return true unless weak_deictics_only?
      return true if safety_critical_turn?

      false
    end

    def strong_followup?
      FOLLOWUP_START_RE.match?(@normalized) || STRONG_ANAPHORA_RE.match?(@normalized)
    end

    def weak_deictics_only?
      stripped = @normalized.gsub(WEAK_DEICTIC_RE, " ")
      !FOLLOWUP_RE.match?(stripped) && !FOLLOWUP_START_RE.match?(stripped)
    end

    def safety_critical_turn?
      RagRetrievalProfile.new(question: @text).safety_critical_query?
    end

    def elliptical?
      return false if self_contained?
      return true if followup_marker?
      return false unless FollowupQueryRewriter.closed_followup_shape?(@text)
      return false if new_task_statement?

      true
    end

    # A short turn that names another component is a new task. A brand, a
    # code, or "¿qué reviso primero?" stays a follow-up.
    def new_task_statement?
      TechnicalReferentResolver.independent_proposition?(@text)
    end

    def substantive?
      self_contained? || (!elliptical? && @words.size >= 6)
    end

    def known_manufacturer(episode)
      fact = episode.fact("manufacturer")
      return nil unless fact&.dig("status") == "known"

      FollowupQueryRewriter.normalize_label(fact["value"])
    end

    def open_episode(decision, before, goal:)
      episode = ActiveEpisode.open(correlation_id: @correlation_id, now: @now)
      assign = goal == :always || substantive? || @words.size >= 6
      episode.assign_goal!(@text, correlation_id: @correlation_id) if assign
      extract!(episode, :full)
      finish(decision, before, episode, compose: false)
    end

    def correct!(current, other)
      episode = current.fork
      episode.touch!(@now)
      episode.write_fact!(
        "manufacturer",
        status: "known",
        value: literal_phrase(other),
        source: "user",
        correlation_id: @correlation_id,
        at: @now.iso8601
      )
      episode.clear_fact!("model")
      episode.clear_identifiers!
      episode.clear_conflicts_for!("manufacturer")
      extract!(episode, :no_brand)
      finish(:corrected, current, episode, compose: true)
    end

    def continue(current, decision, mode, compose:, replace_goal: false, composed: nil)
      episode = current.fork
      episode.touch!(@now)
      episode.assign_goal!(@text, correlation_id: @correlation_id) if replace_goal
      extract!(episode, mode)
      composed = identity_scope_text(episode) if composed == :scope
      finish(decision, current, episode, compose: compose, composed: composed)
    end

    def finish(decision, before, episode, compose:, composed: nil)
      episode.clear_pending!
      composed = compose_text(episode) if composed.nil? && compose
      understanding = Rag::TechnicalUnderstanding.call(
        text: @text,
        episode: episode,
        focus_count: @focus_count,
        prior_turns: @prior_user_turns,
        analysis: @analysis.is_a?(Rag::ConversationalTurnAnalysis) ? @analysis : nil
      )
      Rag::TechnicalUnderstanding.apply!(episode, understanding)
      composed = understanding.retrieval_query if understanding.owns_query && understanding.retrieval_query.present?
      result(decision, outcome_reason(decision), before, episode, composed: composed, understanding: understanding)
    end

    def technical_referent(episode)
      goal = episode.goal
      TechnicalReferentResolver.call(
        text: @text,
        goal_text: goal&.dig("text"),
        goal_correlation_id: goal&.dig("correlation_id"),
        goal_truncated: episode.goal_truncated?,
        prior_turns: @prior_user_turns,
        now: @now
      )
    end

    def break_continuity(current)
      episode = current.fork
      episode.touch!(@now)
      if self_contained? || TechnicalReferentResolver.specified_component?(@text)
        episode.assign_goal!(@text, correlation_id: @correlation_id)
      else
        episode.clear_goal!
      end
      extract!(episode, :facts)
      finish(:continued_self_contained, current, episode, compose: false)
    end

    def continue_with_referent(current, expanded)
      episode = current.fork
      episode.touch!(@now)
      extract!(episode, :facts)
      finish(:continued_elliptical, current, episode, compose: false, composed: expanded)
    end

    def outcome_reason(decision)
      return "budget_exceeded" if @budget
      return "measurement_unbound" if @measurement
      return "unbound_unknown" if @unbound
      return "brand_mention_ignored" if decision == :continued_mention
      return "deictic_referent" if @deictic

      nil
    end

    def result(decision, reason, before, episode, composed: nil, understanding: nil)
      Result.new(
        decision: decision,
        reason: reason,
        state: episode.to_h,
        composed: composed,
        fields_changed: decision == :skipped || decision == :no_episode ? [] : self.class.changed_fields(before, episode),
        understanding: understanding
      )
    end

    def extract!(episode, mode)
      apply_closed_pending!(episode)
      pending = episode.pending_fact&.dig("subject")
      wrote = {}
      wrote["manufacturer"] = write_unknown_manufacturer(episode, pending) if mode != :no_brand
      wrote["model"] = write_unknown_model(episode, pending)
      wrote["fault_code"] = write_absent_code(episode)
      wrote["controller"] = write_unknown_controller(episode, pending)
      wrote["manufacturer"] ||= write_known_manufacturer(episode, pending) if mode != :no_brand
      wrote["model"] ||= write_known_model(episode, pending)
      wrote["fault_code"] ||= write_known_code(episode)
      append_identifiers(episode, wrote) if mode == :full
      @measurement = true if MEASUREMENT_RE.match?(@normalized)
      @deictic = true if DEICTIC_RE.match?(@normalized)
      @unbound = true if unbound_unknown?(pending, wrote)
    end

    def apply_closed_pending!(episode)
      parsed = PendingQuestion.parse_reply(
        @text,
        pending_question: episode.pending_question,
        pending_fact: episode.pending_fact
      )
      return unless parsed

      write_unresolved(episode, "fault_code", "absent_confirmed") if parsed["status"] == "absent"
      episode.clear_pending!
    end

    def write_unknown_manufacturer(episode, pending)
      return nil unless UNKNOWN_RE.match?(@normalized)
      return nil unless BRAND_WORD_RE.match?(@normalized) || pending == "manufacturer"

      write_unresolved(episode, "manufacturer", "unknown_confirmed")
    end

    def write_unknown_controller(episode, pending)
      return nil unless UNKNOWN_RE.match?(@normalized) || SEEK_RE.match?(@normalized)

      subject = pending.presence || episode.pending_question&.dig("type")
      return nil unless subject == "controller" || @normalized.match?(/\b(controlador|controller)\b/)

      write_unresolved(episode, "controller", "unknown_confirmed")
    end

    def write_unknown_model(episode, pending)
      return nil unless UNKNOWN_RE.match?(@normalized) || NO_PLATE_RE.match?(@normalized)
      return nil unless MODEL_WORD_RE.match?(@normalized) || pending == "model"

      write_unresolved(episode, "model", "unknown_confirmed")
    end

    def write_absent_code(episode)
      return nil unless ABSENT_CODE_RE.match?(@normalized)

      write_unresolved(episode, "fault_code", "absent_confirmed")
    end

    def write_unresolved(episode, key, status)
      episode.write_fact!(key, status: status, source: "user", correlation_id: @correlation_id, at: @now.iso8601)
      true
    end

    def write_known_manufacturer(episode, pending)
      literal = if find_brands.size == 1
        literal_phrase(find_brands.first)
      elsif pending == "manufacturer" && @words.size <= 3 && @text.exclude?("?") && @text.exclude?("¿")
        @text.squish
      end
      return nil if literal.blank?

      episode.write_fact!("manufacturer", status: "known", value: literal, source: "user", correlation_id: @correlation_id, at: @now.iso8601)
      literal
    end

    def write_known_model(episode, pending)
      explicit = explicit_model_token
      token = explicit
      if token.nil? && pending == "model"
        single = @text.strip
        token = single if !single.match?(/\s/) && KbDocumentResolver.specific_token?(single)
      end
      return nil if token.blank?

      episode.write_fact!("model", status: "known", value: token, source: "user", correlation_id: @correlation_id, at: @now.iso8601)
      if explicit
        supersede_inherited_manufacturer!(episode)
        reaffirm_mentioned_identifiers!(episode)
      end
      token
    end

    # MODEL_VALUE_RE already requires the modelo/model frame. specific_token?
    # still accepts digit and all-caps designators. A mixed-case name is
    # accepted only inside that frame, and still has to clear length, shape,
    # stopword, and brand guards.
    def explicit_model_token
      token = @text.match(MODEL_VALUE_RE)&.[](1)
      return nil unless declared_model_token?(token)

      token
    end

    def declared_model_token?(token)
      return false if token.blank?
      return false if MODEL_DECLARATION_STOPWORDS.include?(token.downcase)
      return false if brand_token?(token)
      return true if KbDocumentResolver.specific_token?(token)

      token.length >= 4 && token.match?(/\A[A-Za-z][A-Za-z0-9\-]*\z/) &&
        token.match?(/[A-Z]/) && token.match?(/[a-z]/)
    end

    def brand_token?(token)
      label = FollowupQueryRewriter.normalize_label(token)
      MANUFACTURERS.include?(label) || KbDocumentResolver::BRANDS.include?(label)
    end

    # An explicit model is the identity of this turn. A manufacturer written
    # on an earlier turn was not restated, so it cannot keep classifying
    # other equipment as this job. A manufacturer written in this same turn
    # shares the correlation id and stays.
    def supersede_inherited_manufacturer!(episode)
      fact = episode.fact("manufacturer")
      return unless fact&.dig("status") == "known"
      return if fact["correlation_id"].to_s == @correlation_id.to_s

      episode.clear_fact!("manufacturer")
      episode.clear_conflicts_for!("manufacturer")
    end

    # Identifiers already carry correlation_id. A designator repeated in the
    # model declaration joins that turn. Ones left unsaid stay stored, but
    # their old correlation no longer counts as this job.
    def reaffirm_mentioned_identifiers!(episode)
      mentioned = designators.map { |token| FollowupQueryRewriter.normalize_label(token) }
      episode.identifiers.each do |item|
        label = FollowupQueryRewriter.normalize_label(item["value"])
        next unless mentioned.include?(label)

        item["correlation_id"] = @correlation_id.to_s
      end
    end

    def write_known_code(episode)
      code = @normalized.match(KNOWN_CODE_RE)&.[](3)
      return nil if code.blank?

      episode.write_fact!("fault_code", status: "known", value: code, source: "user", correlation_id: @correlation_id, at: @now.iso8601)
      code
    end

    def append_identifiers(episode, wrote)
      excluded = []
      excluded << FollowupQueryRewriter.normalize_label(wrote["manufacturer"]) if wrote["manufacturer"].is_a?(String)
      excluded << FollowupQueryRewriter.normalize_label(wrote["model"]) if wrote["model"].is_a?(String)
      excluded << FollowupQueryRewriter.normalize_label(wrote["fault_code"]) if wrote["fault_code"].is_a?(String)
      designators.each do |token|
        next if excluded.include?(FollowupQueryRewriter.normalize_label(token))

        episode.append_identifier!(token, correlation_id: @correlation_id)
      end
    end

    def unbound_unknown?(pending, wrote)
      return false unless UNKNOWN_RE.match?(@normalized)
      return false if pending.present?
      return false if BRAND_WORD_RE.match?(@normalized) || MODEL_WORD_RE.match?(@normalized) || CODE_WORD_RE.match?(@normalized)
      return false if wrote.values.any?

      true
    end

    def literal_phrase(phrase)
      words = phrase.split
      tokens = @text.scan(/[\p{L}\d]+/)
      norms = tokens.map { |token| FollowupQueryRewriter.normalize_label(token) }
      (0..(norms.length - words.length)).each do |index|
        next unless norms[index, words.length] == words

        return tokens[index, words.length].join(" ")
      end
      phrase
    end

    def compose_text(episode)
      goal_text = episode.goal&.dig("text")
      goal_text = nil if goal_text.blank? || episode.goal_truncated?
      goal_text = composed_problem(goal_text, episode) if goal_text
      visible_turn = retrieval_turn(episode)
      goal_text = nil if goal_text.present? && contains?(visible_turn, goal_text)
      items = identity_items(episode, goal_text, visible_turn)
      loop do
        lines = []
        lines << goal_text if goal_text
        lines << items.map(&:text).join(" ") if items.any?
        lines << visible_turn if visible_turn.present?
        composed = lines.join("\n")
        return composed if composed.length <= FollowupQueryRewriter::MAX_COMPOSED_CHARS

        identifier = items.rindex { |item| item.kind == :identifier }
        if identifier
          items.delete_at(identifier)
          next
        end
        model = items.index { |item| item.kind == :model }
        if model
          items.delete_at(model)
          next
        end
        if goal_text
          goal_text = nil
          next
        end

        @budget = true
        return nil
      end
    end

    # Historical goal stays as stored. The retrieval copy drops a catalog
    # manufacturer that is no longer the active one, which is the brand an
    # explicit correction replaced.
    def composed_problem(goal_text, episode)
      stale = stale_manufacturers(goal_text, user_known(episode, "manufacturer"))
      return goal_text if stale.empty?

      stripped = goal_text.dup
      stale.sort_by { |brand| -brand.length }.each do |brand|
        stripped = stripped.gsub(manufacturer_pattern(brand), " ")
      end
      stripped.squish
    end

    # A corrected turn already wrote Y. The negation sentence still contains X
    # and must not go to retrieval as a keyword.
    def retrieval_turn(episode)
      turn = @text.to_s.strip
      return turn unless correction?
      return turn if stale_manufacturers(turn, user_known(episode, "manufacturer")).empty?

      ""
    end

    def stale_manufacturers(text, active)
      return [] if active.blank?

      active_label = FollowupQueryRewriter.normalize_label(active)
      MANUFACTURERS.select { |brand| brand != active_label && contains?(text, brand) }
    end

    def manufacturer_pattern(brand)
      parts = brand.split.map { |part| Regexp.escape(part) }
      /\b#{parts.join('\s+')}\b/i
    end

    # A follow-up that names no model still has to retrieve inside the model
    # the catalog already confirmed. The goal itself is not pasted.
    def identity_scope_text(episode)
      parts = []
      manufacturer = user_known(episode, "manufacturer")
      model = user_known(episode, "model")
      parts << manufacturer if manufacturer.present? && !contains?(@text, manufacturer)
      parts << model if model.present? && !contains?(@text, model)
      return nil if parts.empty?

      "#{parts.join(" ")}\n#{@text.strip}"
    end

    def identity_items(episode, goal_text, visible_turn)
      items = []
      manufacturer = user_known(episode, "manufacturer")
      items << Item.new(:manufacturer, manufacturer) if manufacturer && !present_in?(goal_text, visible_turn, manufacturer)
      model = user_known(episode, "model")
      items << Item.new(:model, model) if model && !present_in?(goal_text, visible_turn, model)
      # Historical user identifiers stay stored. Retrieval repeats one only
      # when the current goal already states it.
      goal_source = episode.goal&.dig("text")
      episode.identifiers.each do |identifier|
        next unless identifier["source"] == "user"
        next unless contains?(goal_source, identifier["value"])
        next if present_in?(goal_text, visible_turn, identifier["value"])

        items << Item.new(:identifier, identifier["value"])
      end
      code = user_known(episode, "fault_code")
      label = "código #{code}" if code
      items << Item.new(:code, label) if label && !present_in?(goal_text, visible_turn, code) && !present_in?(goal_text, visible_turn, label)
      items
    end

    def user_known(episode, key)
      fact = episode.fact(key)
      return nil unless fact&.dig("status") == "known" && fact["source"] == "user"

      fact["value"]
    end

    def present_in?(goal_text, visible_turn, needle)
      contains?(goal_text, needle) || contains?(visible_turn, needle)
    end

    def contains?(haystack, needle)
      return false if haystack.blank? || needle.blank?

      normalized = FollowupQueryRewriter.normalize_label(haystack)
      label = FollowupQueryRewriter.normalize_label(needle)
      return false if label.blank?

      normalized.match?(/\b#{Regexp.escape(label)}\b/)
    end

    Item = Struct.new(:kind, :text)
  end
end
