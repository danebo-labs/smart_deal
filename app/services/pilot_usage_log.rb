# frozen_string_literal: true

# Structured, non-blocking telemetry for pilot interactions that do not create
# a BedrockQuery row (notably photo cache hits and avoided visual calls).
class PilotUsageLog
  ALLOWED_FIELDS = %i[
    account_id user_id conversation_session_id correlation_id route model
    latency_ms original_latency_ms input_tokens output_tokens cost estimated_cost_avoided
    cache_status result error_class image_digest_prefix canonical_name
    manufacturer model_visible condition visible_codes field_photo_id
    results_count filter_applied rejected_result_count authorized_general_count
    retrieval_denied_reason
    retrieval_query_text retrieval_query_sha requested_k effective_k search_type
    filter_fingerprint retrieval_rank
    generation_mode resolution_mode needs_selection
    answered_relations abstained_relations insufficient_reason
    contexts_delivered groups_total document_id source_uri page chunk_sha256
    excerpt_sha256 excerpt question_sha256 answer_sha256 selector_version
    expansion_mechanism rejection_reasons sources_visible
    retrieval_budget expansion_used route_taken abstention
    retrieval_ms expansion_ms local_ms generation_ms generation_chunks
    semantic_analysis_ms state_ms retrieve_ms rag_ms total_ms
    outcome outcome_reason verbatim_directive generation_input_tokens
    generation_output_tokens generation_prompt_chars attribution_dropped
    ambiguity_detected ambiguity_identifier ambiguity_families
    section_identity attribution_identities attribution_anchors
    stage
    suggestion_document_uids suggestion_scopes knowledge_scope
    episode_id episode_decision episode_fields_changed composed_chars
    interpreter_original_chars interpreter_sent_chars
    original_sha256 effective_sha256 pending_question_type
    turn_interpreter_status turn_interpreter_fallback prompt_version schema_version
    catalog_fingerprint interpreter_move interpreter_assertions catalog_disagreement
    field_rejections mutations_applied pending_outcome clarification_target
    active_photo_context_status state_before_sha256 state_after_sha256
    query_components generation_context context_truncated
    meta_kind evidence_applicability
    relevance_to_goal continuity_action active_photo_id
    writer expected_episode_id current_episode_id dropped
    identity_before identity_after scope_needles identity_conflict
    goal_text goal_source_correlation_id
    interpreter_error_reason
    field_case_id field_turn_id playback_id playback_trigger playback_status spoken_sha256
    provider duration_seconds billed_seconds total_tokens pricing_version
    audio_status audio_bucket audio_object_key audio_sha256 audio_content_type audio_expires_at
  ].freeze

  class << self
    def log(event, **fields)
      payload = {
        event: event.to_s,
        ts: Time.current.iso8601
      }
      fields.slice(*ALLOWED_FIELDS).each do |key, value|
        payload[key] = safe_value(value) unless value.nil?
      end
      Rails.logger.info("[PILOT_USAGE] #{JSON.generate(payload)}")
      PilotEventRecorder.record(event, payload)
      true
    rescue StandardError => e
      Rails.logger.warn("PilotUsageLog failed event=#{event} reason=#{e.class}")
      false
    end

    private

    def safe_value(value)
      case value
      when String then value.first(500)
      when Array then value.first(20).map { |item| item.to_s.first(120) }
      when Numeric, TrueClass, FalseClass then value
      else value.to_s.first(200)
      end
    end
  end
end
