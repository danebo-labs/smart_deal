# frozen_string_literal: true

# app/controllers/concerns/rag_query_concern.rb
# Shared logic for hybrid queries (RAG + Text-to-SQL) across controllers.
# Used by RagController (API/JSON).

module RagQueryConcern
  extend ActiveSupport::Concern

  # Result object for queries.
  RagResult = Struct.new(:success?, :answer, :citations, :retrieved_citations, :doc_refs,
                         :retrieval_trace,
                         :session_id, :documents_uploaded, :images_uploaded, :correlation_id,
                         # Locale actually used to generate this answer (chat chrome/notices
                         # must follow this, never session/html lang — see rag-bedrock rule).
                         :response_locale,
                         :error_type, :error_message, :error_class,
                         # Deterministic-path observability (benchmark plan Fase 7/8).
                         # nil on the generative path.
                         :generation_mode, :model_invoked,
                         :parsed_record_ids, :rendered_record_ids,
                         :record_counts_by_type, :record_ledger_sha256,
                         :retrieved_chunk_sha256s, :deterministic_validation,
                         :quick_replies,
                         # :answered / :abstained when the route computed it structurally
                         # (currently only Rag::StructuredEvidenceRoute); nil elsewhere,
                         # meaning the caller must fall back to the text-based heuristic.
                         :route_outcome,
                         :pending_question, :next_step,
                         :semantic_analysis_ms, :state_ms,                          :retrieve_ms, :generation_ms, :rag_ms,
                         :effective_question,
                         :turn_understanding,
                         :equipment_identity_status,
                         :equipment_identity_reason,
                         :generation_context,
                         :generation_prompt_chars,
                         :context_truncated,
                         :history_answer, :provenance_answer,
                         :companion_turn,
                         :companion_reason,
                         :companion_publication,
                         :case_evidence,
                         :case_outcome,
                         :expected_case_revision,
                         :case_unresolved,
                         :case_retrieval,
                         :provider_rejection,
                         :provider_error_class,
                         :provider_error_message,
                         keyword_init: true)

  # Circled numerals for ① ② ③ lists in table conversion and WA legacy callers.
  CIRCLED_NUMERALS = %w[① ② ③ ④ ⑤ ⑥ ⑦ ⑧ ⑨ ⑩].freeze

  RetrievalScope = Struct.new(:uris, :auto_scope_filter, :force_entity_filter, :reason, keyword_init: true)

  private

  def turn_understanding_for(question, conv_session, episode_turn, retrieval_question, images, documents, pin_label_turn)
    return nil if retrieval_question.present? || images.any? || documents.any? || pin_label_turn
    return episode_turn.understanding if episode_turn.respond_to?(:understanding) && episode_turn.understanding

    episode = if conv_session.respond_to?(:active_episode)
      Rag::ActiveEpisode.parse(conv_session.active_episode)
    else
      Rag::ActiveEpisode.new
    end
    Rag::TechnicalUnderstanding.call(
      text: question,
      episode: episode,
      focus_count: conv_session.respond_to?(:focus_document_ids) ? conv_session.focus_document_ids.size : 0,
      prior_turns: conv_session.respond_to?(:recent_user_turns) ? conv_session.recent_user_turns(Time.current) : [],
      locale: resolve_response_locale(question, conv_session)
    )
  end

  def record_published_turn(answer, mode, model_invoked, correlation_id)
    return unless Rag::ValidationCapture.active?

    payload = {
      "stage" => "publish",
      "result" => "published",
      "answer" => answer,
      "generation_mode" => mode,
      "model_invoked" => model_invoked,
      "citations" => []
    }
    payload["correlation_id"] = correlation_id if correlation_id.present?
    Rag::ValidationCapture.record("published_answer", payload)
  end

  def note_rag_exit(exit_name, condition, correlation_id)
    return unless Rag::ValidationCapture.active?

    payload = { "stage" => "route", "result" => exit_name, "exit" => exit_name, "condition" => condition }
    payload["correlation_id"] = correlation_id if correlation_id.present?
    Rag::ValidationCapture.record("route_exit", payload)
  end

  def service_failure_turn?(episode_turn)
    episode_turn.respond_to?(:reason) && episode_turn.reason.to_s == "service_failure"
  end

  def service_failure_result(question, correlation_id, locale)
    answer = I18n.t("rag.interpreter_service_failure", locale: locale)
    record_published_turn(answer, "service_failure", false, correlation_id)
    RagResult.new(
      success?: true,
      answer: answer,
      citations: [],
      retrieved_citations: [],
      doc_refs: [],
      correlation_id: correlation_id,
      response_locale: locale.to_s,
      generation_mode: "service_failure",
      model_invoked: false,
      effective_question: question
    )
  end

  def meta_result(question, understanding, correlation_id, locale)
    record_published_turn(understanding.clarification, "meta", false, correlation_id)
    RagResult.new(
      success?: true,
      answer: understanding.clarification,
      citations: [],
      retrieved_citations: [],
      doc_refs: [],
      correlation_id: correlation_id,
      response_locale: locale.to_s,
      generation_mode: "meta",
      model_invoked: false,
      effective_question: question,
      turn_understanding: understanding
    )
  end

  def clarify_first_result(question, understanding, correlation_id, locale)
    record_published_turn(understanding.clarification, "clarify_first", false, correlation_id)
    RagResult.new(
      success?: true,
      answer: understanding.clarification,
      citations: [],
      retrieved_citations: [],
      doc_refs: [],
      correlation_id: correlation_id,
      response_locale: locale.to_s,
      generation_mode: "clarify_first",
      model_invoked: false,
      pending_question: pending_from(understanding),
      effective_question: question,
      turn_understanding: understanding
    )
  end

  CompanionPublication = Struct.new(:presented, :history, :route_outcome, :companion_reason, keyword_init: true)

  def publish_companion_answer(answer, result, conv_session, locale:, route_outcome:, companion_reason:)
    text = answer.to_s
    lost = Rag::CompanionTurnPublication.after_guards(text, result[:companion_publication], locale: locale)
    invalid = result[:companion_contract_invalid] == true || lost.present?
    if invalid
      if lost.present? && Rag::ValidationCapture.active?
        Rag::ValidationCapture.record(
          "companion_publication",
          "result" => "rejected_after_guards",
          "reasons" => lost
        )
      end
      replace_case_with_abstain!(result) if result[:case_outcome].to_s == "published"
      return CompanionPublication.new(
        presented: Rag::CompanionTurnPublication.abstain_message(locale),
        history: "",
        route_outcome: :abstained,
        companion_reason: "companion_contract_invalid"
      )
    end

    reconcile_case_publication!(result, text) if result[:case_outcome].to_s == "published"
    attached = field_case_attachment(text, result, conv_session, companion_turn: true)
    history = result[:case_outcome].present? ? result[:case_history].to_s : attached.history
    CompanionPublication.new(
      presented: attached.presented,
      history: history,
      route_outcome: route_outcome,
      companion_reason: companion_reason
    )
  end

  def replace_case_with_abstain!(result)
    recorded = Rag::CompanionCaseRecord.record(
      state: result[:case_evidence_before],
      episode_id: result[:case_episode_id],
      chunks: [],
      published_text: "",
      correlation_id: result[:case_correlation_id],
      outcome: "abstained"
    )
    result[:case_outcome] = "abstained"
    result[:case_evidence] = recorded.state
    result[:case_history] = nil
    result[:case_unresolved] = []
  end

  def reconcile_case_publication!(result, text)
    original = result[:answer].to_s
    if result[:photo_provenance_contract]
      text = Rag::PhotoProvenance.strip(text)
      original = Rag::PhotoProvenance.strip(original)
    end
    return if text == original

    recorded = Rag::CompanionCaseRecord.record(
      state: result[:case_evidence_before],
      episode_id: result[:case_episode_id],
      chunks: result[:case_source_chunks],
      published_text: text,
      correlation_id: result[:case_correlation_id],
      outcome: "published",
      quotes: result.dig(:companion_publication, "quotes")
    )
    result[:case_evidence] = recorded.state
    result[:case_history] = recorded.history_text
    result[:case_unresolved] = recorded.unresolved
  end

  def companion_published_pending(pending, attached, conv_session = nil)
    return nil if attached.respond_to?(:route_outcome) && attached.route_outcome.to_s == "abstained"

    retained = if conv_session.respond_to?(:active_episode)
      Rag::ActiveEpisode.parse(conv_session.active_episode)&.pending_question
    end
    presented = attached.respond_to?(:presented) ? attached.presented.to_s : ""
    kept = Rag::PendingQuestion.presented(pending, presented, retained: retained)
    history = attached.respond_to?(:history) ? attached.history.to_s : ""
    return kept if kept.nil? || history.blank?

    Rag::PendingQuestion.presented(kept, history, retained: retained)
  end

  def field_case_attachment(answer, result, conv_session, companion_turn: false)
    episode = if conv_session.respond_to?(:active_episode)
      Rag::ActiveEpisode.parse(conv_session.active_episode)
    end
    Rag::FieldCaseRecord.attach(
      answer,
      episode: episode,
      generation_mode: result[:generation_mode],
      companion_turn: companion_turn
    )
  end

  def append_turn_clarification(answer, pending_question, understanding, result)
    return [ answer, pending_question ] if understanding.nil? || understanding.clarification.blank?
    return [ answer, pending_question ] if understanding.clarify_first?
    return [ answer, pending_question ] if understanding.ask_when == :absence && !absence_answer?(answer, result)

    text = "#{answer.to_s.rstrip}\n\n#{understanding.clarification}"
    [ text, pending_from(understanding) || pending_question ]
  end

  def absence_answer?(answer, result)
    return true if result[:route_outcome].to_s == "abstained"
    return true if result[:abstention] == true

    answer.to_s.match?(/no (contiene|aparece|est[aá]|define|hay una definici[oó]n)|no information|does not define/i)
  end

  def pending_from(understanding)
    question = understanding.pending_question if understanding.respond_to?(:pending_question)
    return question if question.is_a?(Hash)
    return nil if understanding.pending_subject.blank?

    { "type" => understanding.pending_subject }
  end

  def ignore_shadow_analysis(_analysis)
    nil
  end

  # Executes a query through the orchestrator, which classifies intent
  # and delegates to either BedrockRagService (knowledge base) or
  # SqlGenerationService (database) as appropriate.
  #
  # @param question [String] The question to query
  # @param images [Array<Hash>] Optional images as [{ data: "base64...", media_type: "image/png" }]
  # @param documents [Array<Hash>] Optional docs as [{ data: "base64...", media_type: "text/plain", filename: "x.txt" }]
  # @param session_id [String, nil] Bedrock session for multi-turn
  # @param response_locale [Symbol, String, nil] Force :en / :es; nil = detect from question
  # @param force_entity_filter [Boolean] When true, forces BedrockRagService to scope
  #   retrieval to entity_s3_uris regardless of the question text.
  # @return [RagResult]
  def execute_rag_query(question, images: [], documents: [], session_id: nil, response_locale: nil,
                        session_context: nil, conv_session: nil, entity_s3_uris: [],
                        output_channel: nil, force_entity_filter: nil, account: nil, user_id: nil,
                        correlation_id: nil, field_photo_id: nil, conversation_session_id: nil,
                        episode_turn: nil, conversational_turn_analysis: nil,
                        apply_photo_continuity: true, retrieval_question: nil,
                        equipment_identity: :omit, raw_question: nil, context_truncated: nil,
                        omit_evidence_records: false)
    question  = question.to_s.strip
    images    = Array(images).compact
    documents = Array(documents).compact
    # P1 shadow perception is observational. Effective query stays v4.
    ignore_shadow_analysis(conversational_turn_analysis)

    if question.blank? && images.empty? && documents.empty?
      note_rag_exit("blank_question", "blank_question", correlation_id)
      return RagResult.new(success?: false, error_type: :blank_question)
    end

    if service_failure_turn?(episode_turn)
      note_rag_exit("service_failure", "interpreter_exhausted", correlation_id)
      locale = (response_locale.presence || :es).to_sym
      return service_failure_result(question, correlation_id, locale)
    end

    resolved_response_locale = resolve_response_locale(question, conv_session, override: response_locale)
    resolved_output_channel = output_channel&.to_sym || :web

    resolved_account = account || current_account
    # `question` stays the raw turn for locale, pin labels, and episode exclude.
    # Only retrieval/generation sees `effective_question`.
    followup = nil
    effective_question = question
    # A message that is only a selected manual's name is the technician's
    # question. Document Focus already holds the scope, so this turn is not
    # rewritten into the previous problem and it is not answered with a canned
    # confirmation.
    pin_label_turn = images.empty? && documents.empty? && selection_turn?(question, conv_session)
    understanding = turn_understanding_for(question, conv_session, episode_turn, retrieval_question, images, documents, pin_label_turn)
    if understanding.respond_to?(:meta?) && understanding.meta?
      note_rag_exit("meta", "move_meta", correlation_id)
      return meta_result(question, understanding, correlation_id, resolved_response_locale)
    end
    if understanding&.clarify_first?
      note_rag_exit("clarify_first", understanding.decision.to_s, correlation_id)
      return clarify_first_result(question, understanding, correlation_id, resolved_response_locale)
    end
    if retrieval_question.present?
      effective_question = retrieval_question.to_s
    elsif understanding&.owns_query && understanding.retrieval_query.present?
      effective_question = understanding.retrieval_query
    elsif images.empty? && documents.empty? && conv_session && !pin_label_turn
      if episode_turn_owns_thread?(episode_turn)
        # `question` stays the raw turn. Composition never reassigns it.
        effective_question = episode_turn.composed.presence || question
      else
        followup = Rag::FollowupQueryRewriter.call(
          question: question,
          conversation_session: conv_session,
          account: resolved_account,
          correlation_id: correlation_id
        )
        effective_question = followup.applied ? followup.question : question
        log_rag_followup(followup, question, correlation_id)

        if thread_menu_applicable?(followup, conv_session, resolved_output_channel) &&
           !selection_turn?(question, conv_session)
          thread = Rag::EpisodeThreadResolver.call(
            question: question,
            conversation_session: conv_session,
            correlation_id: correlation_id,
            locale: resolved_response_locale,
            now: Time.current
          )
          effective_question = thread.composed if thread.outcome == :join
        end
      end
    end

    resolver_matches = if followup&.applied
      followup.catalog_matches
    else
      KbDocumentResolver.resolve_scoped(effective_question, account: resolved_account)
    end
    pinned_uris = Array(entity_s3_uris).compact

    # A question does not pin a document, and it does not drop one the
    # technician already selected. Catalog matches stay in Query Resolution.
    # The selected set is the retrieval scope.
    scope = resolve_retrieval_scope(pinned_uris: pinned_uris)
    merged_session_context = merge_resolver_context(
      session_context, Array(resolver_matches), in_scope_uris: scope.uris
    )
    merged_session_context = merge_selection_intent(
      merged_session_context, question, conv_session
    )

    if pinned_uris.any?
      Rails.logger.info(
        "RagQueryConcern: scope reason=#{scope.reason} pinned=#{pinned_uris.size} " \
        "retrieval=#{scope.uris.size}"
      )
    end

    resolved_force_filter = if scope.uris.any?
      true
    elsif force_entity_filter.nil?
      scope.force_entity_filter
    else
      force_entity_filter
    end
    document_uids           = documents.map { SecureRandom.uuid }
    identity_kwargs = equipment_identity.equal?(:omit) ? {} : { equipment_identity: equipment_identity }

    technician_question = raw_question.nil? ? question : raw_question.to_s
    result = QueryOrchestratorService.new(
      effective_question,
      raw_question:        technician_question,
      context_truncated:   context_truncated,
      images:              images,
      documents:           documents,
      document_uids:       document_uids,
      account:             resolved_account,
      session_id:          session_id,
      response_locale:     resolved_response_locale,
      session_context:     merged_session_context,
      conv_session:        conv_session,
      entity_s3_uris:      scope.uris,
      auto_scope_filter:   scope.auto_scope_filter,
      output_channel:      resolved_output_channel,
      force_entity_filter: resolved_force_filter,
      user_id:             user_id,
      conversation_session_id: conversation_session_id || (conv_session.id if conv_session.respond_to?(:id)),
      correlation_id:      correlation_id,
      field_photo_id:      field_photo_id,
      apply_photo_continuity: apply_photo_continuity,
      omit_evidence_records: omit_evidence_records == true,
      **identity_kwargs
    ).execute

    # AnswerSafetyProcessor already runs once inside BedrockRagService#query with
    # the full evidence context (native citations or the fallback_retrieve chunks).
    # Re-running it here would degrade correct answers a second time, so the
    # concern only applies the unit guard and presentation sanitization.
    case_reports = if result[:case_episode_id].present? && conv_session&.live_episode_id == result[:case_episode_id]
      conv_session.episode_user_messages
    end
    guarded = Rag::SourceFidelityGuard.call(
      answer: result[:answer],
      evidence_texts: Rag::SourceFidelityGuard.evidence_texts(result[:retrieved_citations]),
      allowed_texts: Rag::SourceFidelityGuard.allowed_texts(
        question: question,
        effective_question: effective_question,
        session_context: merged_session_context
      ) + Array(case_reports),
      locale: resolved_response_locale,
      correlation_id: result[:correlation_id] || correlation_id
    )
    sanitized_answer = sanitize_answer(guarded[:answer], channel: resolved_output_channel)
    if Rag::ValidationCapture.active? && sanitized_answer != result[:answer]
      Rag::ValidationCapture.record(
        "answer_presentation", "before" => result[:answer], "after" => sanitized_answer,
        "fidelity_removed" => guarded[:removed]
      )
    end
    quick_replies    = result[:quick_replies]
    pending_question = result[:pending_question]
    route_outcome = result[:route_outcome]
    companion_reason = result[:companion_reason]
    unless result[:companion_turn]
      sanitized_answer, pending_question = append_turn_clarification(
        sanitized_answer, pending_question, understanding, result
      )
    end
    photo_episode = Rag::PhotoProvenance.episode_for(conv_session)
    result[:photo_provenance_contract] = true if photo_episode
    attached = if result[:companion_turn]
      publish_companion_answer(
        sanitized_answer,
        result,
        conv_session,
        locale: resolved_response_locale,
        route_outcome: route_outcome,
        companion_reason: companion_reason
      )
    else
      field_case_attachment(sanitized_answer, result, conv_session)
    end
    route_outcome = attached.route_outcome if attached.respond_to?(:route_outcome) && attached.route_outcome
    companion_reason = attached.companion_reason if attached.respond_to?(:companion_reason) && attached.companion_reason
    next_step = result[:next_step]
    if next_step && next_step.pending && attached.presented.to_s.exclude?(next_step.pending.fetch("question"))
      restored = [ attached.presented, next_step.line ].compact_blank.join("\n\n")
      attached.presented = restored
      attached.history = [ attached.history, next_step.line ].compact_blank.join("\n\n")
    end
    pending_question = companion_published_pending(pending_question, attached, conv_session) if result[:companion_turn] && !next_step

    provenance_answer = attached.presented if photo_episode && Rag::PhotoProvenance.marked?(attached.presented)
    RagResult.new(
      success?:            true,
      answer:              provenance_answer ? Rag::PhotoProvenance.strip(provenance_answer) : attached.presented,
      provenance_answer:   provenance_answer,
      citations:           result[:citations],
      retrieved_citations: result[:retrieved_citations],
      doc_refs:            result[:doc_refs],
      retrieval_trace:     result[:retrieval_trace],
      session_id:          result[:session_id],
      documents_uploaded:  result[:documents_uploaded],
      images_uploaded:     result[:images_uploaded],
      correlation_id:      result[:correlation_id],
      response_locale:     resolved_response_locale.to_s,
      generation_mode:     result[:generation_mode],
      model_invoked:       result.key?(:model_invoked) ? result[:model_invoked] : nil,
      parsed_record_ids:   result[:parsed_record_ids],
      rendered_record_ids: result[:rendered_record_ids],
      record_counts_by_type:    result[:record_counts_by_type],
      record_ledger_sha256:     result[:record_ledger_sha256],
      retrieved_chunk_sha256s:  result[:retrieved_chunk_sha256s],
      deterministic_validation: result[:deterministic_validation],
      quick_replies:             quick_replies,
      route_outcome:            route_outcome,
      companion_turn:           result[:companion_turn],
      companion_reason:         companion_reason,
      companion_publication:    result[:companion_publication],
      pending_question:         pending_question,
      next_step:                next_step,
      retrieve_ms:              result[:retrieve_ms],
      generation_ms:            result[:generation_ms],
      rag_ms:                   result[:rag_ms],
      effective_question:       effective_question,
      turn_understanding:       understanding,
      equipment_identity_status: result[:equipment_identity_status],
      equipment_identity_reason: result[:equipment_identity_reason],
      generation_context: result[:generation_context],
      generation_prompt_chars: result[:generation_prompt_chars],
      context_truncated: result[:context_truncated],
      history_answer: provenance_answer && attached.history ? Rag::PhotoProvenance.strip(attached.history) : attached.history,
      case_evidence: result[:case_evidence],
      case_outcome: result[:case_outcome],
      expected_case_revision: result[:expected_case_revision],
      case_unresolved: result[:case_unresolved],
      case_retrieval: result[:case_retrieval],
      provider_rejection: result[:provider_rejection],
      provider_error_class: result[:provider_error_class],
      provider_error_message: result[:provider_error_message]
    )
  rescue ImageCompressionService::CompressionError => e
    log_rag_error("Image compression", e)
    RagResult.new(success?: false, error_type: :image_compression, error_message: e.message, error_class: e.class.name)
  rescue BedrockRagService::MissingKnowledgeBaseError => e
    log_rag_error("RAG config error", e)
    RagResult.new(success?: false, error_type: :config_error, error_message: e.message, error_class: e.class.name)
  rescue BedrockRagService::BedrockServiceError => e
    log_rag_error("RAG AWS error", e)
    RagResult.new(success?: false, error_type: :service_error, error_message: e.message, error_class: e.class.name)
  rescue SqlGenerationService::SqlExecutionError => e
    log_rag_error("SQL execution error", e)
    RagResult.new(success?: false, error_type: :service_error, error_message: e.message, error_class: e.class.name)
  rescue StandardError => e
    log_rag_error("Query unexpected error", e, include_backtrace: true)
    RagResult.new(success?: false, error_type: :unexpected_error, error_message: e.message, error_class: e.class.name)
  end

  # An episode decision is the only thread reading while the turn flag is on.
  # The rewriter and the thread menu stay for :no_episode, :skipped, and no result.
  def episode_turn_owns_thread?(episode_turn)
    return false unless Rag::FieldCompanionTurnFlag.enabled?
    return false if episode_turn.nil?

    decision = episode_turn.decision&.to_sym
    decision.present? && decision != :no_episode && decision != :skipped
  end

  def thread_menu_applicable?(followup, conv_session, output_channel)
    return false unless Rag::ThreadMenuFlag.enabled?
    return false if followup.nil? || followup.applied
    return false if %w[no_session non_web_channel account_mismatch].include?(followup.reason)
    return false if output_channel == :whatsapp
    return false unless conv_session.respond_to?(:channel)

    (output_channel == :web && conv_session.channel == "web") ||
      (SharedSession::ENABLED && conv_session.channel == SharedSession::CHANNEL && output_channel != :whatsapp)
  end

  def log_rag_followup(followup, original, correlation_id)
    effective = followup.applied ? followup.question : original
    catalog_ids = Array(followup.catalog_matches).filter_map { |match| match.document&.id }
    Rails.logger.info(
      "[RAG_FOLLOWUP] applied=#{followup.applied} reason=#{followup.reason} " \
      "correlation_id=#{correlation_id} " \
      "previous_correlation_id=#{followup.previous_correlation_id} " \
      "original_sha256=#{Digest::SHA256.hexdigest(original.to_s)} " \
      "effective_sha256=#{Digest::SHA256.hexdigest(effective.to_s)} " \
      "original_chars=#{original.to_s.length} effective_chars=#{effective.to_s.length} " \
      "catalog_ids=#{catalog_ids.join(',')}"
    )
  end

  # Defensive sanitizer applied to model answers before delivery.
  # Strips markdown headers, converts pipe-tables to ① ② ③ lists, collapses blank lines.
  # @param channel [Symbol] reserved for future per-channel rules
  def sanitize_answer(text, channel: :web) # rubocop:disable Lint/UnusedMethodArgument
    return "" if text.blank?

    out = text.dup
    out = strip_markdown_headers(out)
    out = strip_markdown_labels(out)
    out = convert_markdown_tables(out)
    out = collapse_blank_lines(out)
    out.strip
  end

  # Discard boilerplate headings. A technical heading can name the subject
  # of the next sentence, so keep its words when flattening Markdown.
  GENERIC_ANSWER_HEADING = /\A(?:respuesta|answer|title|t[ií]tulo|encabezado|datos? faltantes?|missing (?:data|information)|recomendaci[oó]n|recommendation|conclusi[oó]n|conclusion):?\z/i.freeze

  def strip_markdown_headers(text)
    text.gsub(/^[ \t]*\#{1,6}[ \t]+([^\n]+)\n?/) do
      title = Regexp.last_match(1).strip
      title.match?(GENERIC_ANSWER_HEADING) || title.match?(Rag::CompanionTurnPublication::CITATION_PATTERN) ? "" : "**#{title}**\n"
    end
  end

  # CG-D19, amended 2026-10-15 (Lahiri) and 2026-10-22.
  # Form only: the rule does not classify what a label means.
  # A bold subject followed by prose stays («**Chapa nivel 3** aparece…»,
  # «**J26** — …»).
  # A colon label keeps its words and loses the asterisks, on its own line
  # or in front of prose («**Datos faltantes:**» → «Datos faltantes:»,
  # «**Recomendación:** Consulta el manual.» → «Recomendación: Consulta el manual.»).
  # There is no exception by digit or by a word list.
  # A line that is only bold keeps every word and loses the delimiters
  # («**Respuesta**» → «Respuesta»). Punctuation, numbering, length, and
  # vocabulary do not decide. Horizontal rules and empty bold go.
  # Markdown headings stay in strip_markdown_headers.
  BOLD_ONLY_LINE_PATTERN = /^([ \t]*)\*\*([^*\n]+)\*\*[ \t]*(\n|\z)/.freeze
  BOLD_COLON_LABEL_PATTERN = /^([ \t]*)\*\*([^*\n]{1,80}?)(?::\*\*|\*\*:)/.freeze
  HORIZONTAL_RULE_PATTERN = /^[ \t]*(?:-{3,}|\*{3,}|_{3,})[ \t]*\n?/.freeze

  def strip_markdown_labels(text)
    text
      .gsub(BOLD_ONLY_LINE_PATTERN) { "#{Regexp.last_match(1)}#{Regexp.last_match(2)}#{Regexp.last_match(3)}" }
      .gsub(BOLD_COLON_LABEL_PATTERN) { "#{Regexp.last_match(1)}#{Regexp.last_match(2)}:" }
      .gsub(HORIZONTAL_RULE_PATTERN, "")
  end

  TABLE_ROW_PATTERN     = /\A\s*\|.*\|\s*\z/.freeze
  TABLE_DIVIDER_PATTERN = /\A\s*\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)+\|?\s*\z/.freeze

  def convert_markdown_tables(text)
    lines = text.split("\n", -1)
    out   = []
    i     = 0

    while i < lines.length
      line = lines[i]
      nxt  = lines[i + 1]

      if line&.match?(TABLE_ROW_PATTERN) && nxt&.match?(TABLE_DIVIDER_PATTERN)
        header_cells = split_table_row(line)
        i += 2
        row_idx = 0
        while i < lines.length && lines[i].match?(TABLE_ROW_PATTERN)
          row_cells = split_table_row(lines[i])
          bullet    = CIRCLED_NUMERALS[row_idx] || "#{row_idx + 1}."
          label     = row_cells.first.to_s.strip
          rest      = header_cells.drop(1).zip(row_cells.drop(1)).map { |h, v|
            "#{h.to_s.strip}: #{v.to_s.strip}"
          }.reject { |s| s.end_with?(": ") }.join(" — ")
          out << (rest.empty? ? "#{bullet} #{label}" : "#{bullet} #{label} — #{rest}")
          row_idx += 1
          i += 1
        end
      else
        out << line
        i += 1
      end
    end

    out.join("\n")
  end

  def split_table_row(row)
    row.strip.sub(/\A\|/, '').sub(/\|\z/, '').split('|').map(&:strip)
  end

  def collapse_blank_lines(text)
    text.gsub(/\n{3,}/, "\n\n")
  end

  # Renders JSON error response for API endpoints.
  def render_rag_json_error(result)
    error_config = json_error_config(result.error_type)
    render json: { message: error_config[:message], status: 'error' }, status: error_config[:http_status]
  end

  def json_error_config(error_type)
    case error_type
    when :blank_question
      { message: 'Question cannot be empty', http_status: :bad_request }
    when :image_compression
      { message: I18n.t('rag.image_compression_failed'), http_status: :bad_request }
    when :config_error
      { message: 'RAG service is not properly configured', http_status: :internal_server_error }
    when :service_error
      { message: 'Error querying knowledge base', http_status: :bad_gateway }
    when :unexpected_error
      { message: 'Unexpected error processing request', http_status: :internal_server_error }
    else
      { message: 'Unknown error', http_status: :internal_server_error }
    end
  end

  # Resolves the generation locale with conversation continuity.
  # Field technicians type short, accent-less follow-ups (e.g. "Instalar") that
  # the question-only detector classifies as :en. To prevent the assistant from
  # switching languages mid-thread, we bias toward :es when any recent turn was
  # confidently Spanish.
  #
  # Precedence:
  #   1. Explicit override (response_locale: ...)
  #   2. Confident current question language (:es by detector, or :en with >=4 tokens)
  #   3. Recent conversation language (last ~6 turns)
  #   4. App default (I18n.locale, currently :es)
  HISTORY_LOCALE_LOOKBACK = 6
  HISTORY_MIN_CONTENT_LEN = 8
  CURRENT_QUERY_LOCALE_MIN_TOKENS = 4

  def resolve_response_locale(question, conv_session, override: nil)
    return override.to_sym if override.present?

    detected = BedrockRagService.detect_language_from_question(question)
    return detected if current_question_locale_confident?(question, detected)

    history_locale = detect_locale_from_history(conv_session)
    return history_locale if history_locale.present?

    detected
  end

  def current_question_locale_confident?(question, detected)
    return true if detected == :es && BedrockRagService.strong_spanish_evidence?(question)

    tokens = question.to_s.downcase.scan(/\b[a-z]+\b/)
    detected == :en && tokens.size >= CURRENT_QUERY_LOCALE_MIN_TOKENS
  end

  def detect_locale_from_history(conv_session)
    return nil unless conv_session.respond_to?(:conversation_history)

    history = Array(conv_session.conversation_history).last(HISTORY_LOCALE_LOOKBACK)
    history.reverse_each do |msg|
      content = msg["content"].to_s
      next if content.length < HISTORY_MIN_CONTENT_LEN

      return :es if BedrockRagService.strong_spanish_evidence?(content)
      return :en if BedrockRagService.strong_english_evidence?(content)
    end
    nil
  end

  def merge_resolver_context(session_context, resolver_matches, in_scope_uris: nil)
    matches = Array(resolver_matches).compact
    return session_context if matches.empty?

    matches = matches.uniq { |match| match.document.display_s3_uri(KbDocument::KB_BUCKET) }
    scoped_uris = Array(in_scope_uris).compact

    if scoped_uris.empty?
      in_scope     = matches
      out_of_scope = []
    else
      in_scope     = matches.select { |match| scoped_uris.include?(match.document.display_s3_uri(KbDocument::KB_BUCKET)) }
      out_of_scope = matches - in_scope
    end

    return session_context if in_scope.empty? && out_of_scope.empty?

    lines = in_scope.map { |match| format_resolver_match_line(match) }
    block = <<~BLOCK.strip
      ## Query Resolution
      The user's query mentions documents that exist in the catalog. Treat the names below and any of their aliases as references to the SAME physical document. Do NOT claim the document is not found.
      #{lines.join("\n")}
    BLOCK

    if out_of_scope.any?
      out_lines = out_of_scope.map { |match| format_resolver_match_line(match) }
      block = [
        block,
        "Also in catalog but NOT consulted this turn (do not cite, do not describe their content):",
        out_lines.join("\n")
      ].join("\n")
    end

    [ session_context.presence, block ].compact.join("\n\n")
  end

  def format_resolver_match_line(match)
    doc        = match.document
    aliases    = Array(doc.aliases).map(&:to_s).compact_blank.first(5)
    alias_note = aliases.any? ? " (aka: #{aliases.join(', ')})" : ""
    "- \"#{doc.display_name}\" → #{doc.s3_key}#{alias_note}"
  end

  # Retired with auto-scope. Prior WhatsApp turns no longer choose a manual
  # or carry one into this retrieve.
  def inherit_episode_scope(_question, _conv_session, _account)
    [ [], [] ]
  end

  def auto_scope_uris_from(_resolver_matches)
    []
  end

  def mentioned_uris_from(resolver_matches)
    Array(resolver_matches).filter_map { |match| match.document.display_s3_uri(KbDocument::KB_BUCKET) }.uniq
  end

  # Catalog matches are not a pin. Only the technician's document pin
  # narrows retrieval; an unpinned question searches the shared corpus.
  def resolve_retrieval_scope(pinned_uris:, **)
    if pinned_uris.empty?
      RetrievalScope.new(
        uris: [],
        auto_scope_filter: false,
        force_entity_filter: false,
        reason: "open"
      )
    else
      RetrievalScope.new(
        uris: pinned_uris,
        auto_scope_filter: false,
        force_entity_filter: true,
        reason: "pin_only"
      )
    end
  end

  # Bounded instruction for a pin-name selection turn with a live episode.
  # Jesús T3 (Fase 5 replay) treated the pin name as a request for a general
  # Elemont summary. Keep the user question literal; do not add procedures.
  def merge_selection_intent(session_context, question, conv_session)
    return session_context unless Rag::EpisodeScopeFlag.enabled?
    return session_context unless selection_turn?(question, conv_session)
    return session_context unless conv_session.respond_to?(:episode_user_messages)

    previous = conv_session.episode_user_messages(exclude: question).last
    return session_context if previous.blank?

    selected = question.to_s.strip
    block = <<~BLOCK.strip
      ## Selection Turn
      The technician named "#{selected}" to select that pinned document, not to request a general summary.
      Active problem from the previous user turn: "#{previous}"
      Continue that problem. Do not write a general document summary unless the user explicitly asked for one. Do not invent procedures or values.
    BLOCK

    [ session_context.presence, block ].compact.join("\n\n")
  end

  def selection_turn?(question, conv_session)
    entities = focus_entities(conv_session)
    return false if entities.blank?

    normalized = normalize_entity_label(question)
    return false if normalized.blank?

    entities.any? do |key, meta|
      [ key, meta["canonical_name"], *Array(meta["aliases"]) ]
        .compact
        .any? { |label| normalize_entity_label(label) == normalized }
    end
  end

  def focus_entities(conv_session)
    return {} unless conv_session
    if conv_session.respond_to?(:uses_document_focus?) && conv_session.uses_document_focus?
      return conv_session.document_focus_scope_index
    end
    return {} unless conv_session.respond_to?(:active_entities)

    conv_session.active_entities
  end

  # Misma normalización que Rag::PinnedEntityScopeResolver#normalize.
  def normalize_entity_label(value)
    value.to_s
         .unicode_normalize(:nfkd)
         .gsub(/\p{Mn}/, "")
         .downcase
         .gsub(/[^\p{L}\d]+/, " ")
         .squish
  end

  # The ask path does not call this. A question no longer drops a selected document.
  def resolve_pinned_scope(question, conv_session, pinned_uris)
    return pinned_uris unless pinned_uris.many?

    entities = focus_entities(conv_session)
    return pinned_uris if entities.blank?

    result = Rag::PinnedEntityScopeResolver.new(
      question: question,
      active_entities: entities,
      allowed_uris: pinned_uris
    ).resolve

    if result.narrowed
      Rails.logger.info(
        "RagQueryConcern: narrowed pinned retrieval to #{result.matched_keys.join(', ')}"
      )
    end

    result.uris
  end

  def log_rag_error(prefix, error, include_backtrace: false)
    message = "#{prefix}: #{error.message}"
    message += "\n#{error.backtrace.first(5).join("\n")}" if include_backtrace

    if include_backtrace
      Rails.logger.fatal(message)
    else
      Rails.logger.error(message)
    end
  end
end
