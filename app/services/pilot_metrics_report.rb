# frozen_string_literal: true

# Read-only daily pilot report. BedrockQuery is canonical for real LLM calls;
# structured logs cover zero-cost cache reuse and evidence-quality signals.
class PilotMetricsReport
  BEDROCK_COLUMNS = %i[
    source route latency_ms model_id input_tokens output_tokens
    cache_read_tokens cache_creation_tokens account_id user_id
    conversation_session_id created_at user_query correlation_id token_source
  ].freeze
  VALID_OUTCOMES = %w[answered abstained failed].freeze
  ABSENCE_PATTERNS = {
    data_not_available: /
      DATA_NOT_AVAILABLE |
      El\ documento\ no\ incluye\ este\ dato |
      The\ document\ does\ not\ include\ this\ information
    /ix,
    require_field_verification: /
      REQUIRES?_FIELD_VERIFICATION |
      Verificar\ en\ campo\ o\ en\ el\ esquema\ completo |
      Verify\ in\ the\ field\ or\ against\ the\ complete\ schematic
    /ix
  }.freeze
  REFORMULATION_WINDOW = 10.minutes
  RECENT_QUESTIONS_LIMIT = 50

  def initialize(date: nil, from: nil, to: nil, usage_log_path: nil, user_ids: nil,
                 roles: nil, include_raw_questions: false, account_id: nil)
    from_date = from&.to_date
    to_date   = (to || from)&.to_date || date&.to_date
    @date     = to_date
    @range    = from_date ? from_date.in_time_zone.beginning_of_day..to_date.in_time_zone.end_of_day : @date.in_time_zone.all_day
    @usage_log_path = usage_log_path.presence
    @user_ids = Array(user_ids).filter_map { |value| Integer(value, exception: false) }.uniq
    @account_id = account_id
    @roles = Array(roles).filter_map { |role| role.to_s.presence }.uniq
    @include_raw_questions = include_raw_questions
  end

  def as_json(*)
    rows = bedrock_rows
    log_data = read_log_data
    @usage_logs_loaded = %w[loaded partial].include?(log_data[:status])
    @durable_package = Rag::DurableTrace.export(range: @range, user_ids: @user_ids, account_id: @account_id)
    dialogue = Rag::FieldCaseDialogue.new(
      range: @range,
      user_ids: @user_ids,
      account_id: @account_id,
      traces: Array(@durable_package && @durable_package[:turns])
    )
    @field_case_threads = dialogue.call
    @field_turn_correlations = dialogue.correlation_ids
    attach_field_publication_to_traces!
    messages, sessions = daily_messages_and_sessions
    merge_durable_archive!(Rag::DurableTrace.archive_rows(range: @range, user_ids: @user_ids, account_id: @account_id))
    interaction_report = interactions(rows, log_data[:pilot], log_data[:quality], log_data[:audit])
    attach_durable_dialogue!(interaction_report)
    attach_field_answers!(interaction_report)
    attach_session_turns!(interaction_report, @session_archive)
    users = user_reports(rows, log_data[:pilot], log_data[:quality], messages)
    accounts = account_reports(rows, log_data[:pilot], log_data[:quality], messages)
    gap_signals = knowledge_gap_signals(messages)

    {
      date: @date.to_s,
      timezone: Time.zone.name,
      generated_at: Time.current.iso8601,
      export_window: { from: @range.begin.iso8601, until: (@range.end.to_date + 1).in_time_zone.iso8601 },
      technical_and_cost: {
        totals: totals(rows, log_data[:pilot]),
        cost_authority: cost_authority(rows),
        volume_by_source: volume_by_source(rows),
        query_latency_by_route: query_latency_by_route(rows),
        model_usage: model_usage(rows),
        interaction_trace: interaction_trace(rows, log_data[:pilot], log_data[:quality]),
        internal_calls: internal_calls(log_data[:pilot]),
        evidence_route_summary: evidence_route_summary(log_data[:pilot]),
        traceability: traceability(log_data[:pilot]),
        cost_summary: cost_summary(rows, log_data[:pilot]),
        voice_usage: VoiceUsageReport.call(range: @range, account_id: @account_id, user_ids: @user_ids),
        per_user: users,
        per_account: accounts
      },
      interactions: interaction_report,
      session_archive: session_archive_export,
      field_case_threads: Array(@field_case_threads),
      voice_transcriptions: voice_transcriptions,
      durable_traces: Array(@durable_package && @durable_package[:turns]),
      adoption_signals: adoption_signals(rows, log_data[:pilot], messages, sessions),
      repeat_usage: repeat_usage(log_data[:pilot]),
      evidence_quality: evidence_quality(log_data[:quality]),
      knowledge_gap_signals: gap_signals,
      commercial_outcomes: {
        status: "REQUIRES_MANUAL_SURVEY",
        required_fields: %w[
          time_to_resolution_minutes resolved_in_first_interaction
          escalation_avoided repeat_visit_avoided technician_helpfulness_score
          confidence_before confidence_after safety_risk_identified
        ]
      },
      data_quality: {
        usage_log: log_data[:status],
        usage_log_source: log_data[:source],
        invalid_log_lines: log_data[:invalid_lines],
        log_first_ts: log_data[:first_ts],
        log_last_ts: log_data[:last_ts],
        roles_declared: log_data[:roles_declared],
        missing_roles: log_data[:missing_roles],
        legacy_cache_hit_latencies_excluded: log_data[:pilot].count do |event|
          event[:event] == "photo_completed" && event[:cache_status] == "hit" && event[:original_latency_ms].nil?
        end,
        messages_without_timestamp_excluded: @messages_without_timestamp.to_i,
        unattributed_messages: messages.count { |message| message[:user_id].nil? },
        limits: [
          "Commercial outcomes require a field survey and are never inferred from LLM activity.",
          "RAG sources come from per-interaction quality telemetry, not the session's current document snapshot.",
          "RAG token counts may be estimated where Bedrock RetrieveAndGenerate omits provider usage.",
          "Device capture only records the web channel, so desktop and mobile cannot be distinguished."
        ]
      },
      manual_batches: manual_batches
    }
  end

  private

  def voice_transcriptions
    VoiceUsageReport.scope(range: @range, account_id: @account_id, user_ids: @user_ids).order(:occurred_at, :id)
      .pluck(:correlation_id, :account_id, :user_id, :occurred_at, :payload).map do |id, account_id, user_id, time, payload|
        payload.except("ts", "event").merge("dictation_id" => id, "account_id" => account_id, "user_id" => user_id,
          "occurred_at" => time.iso8601)
      end
  end

  def bedrock_rows
    scope = BedrockQuery.where(created_at: @range)
    scope = scope.where(account_id: @account_id) if @account_id
    scope = scope.where(user_id: @user_ids) if @user_ids.any?
    scope.pluck(*BEDROCK_COLUMNS).map do |values|
      BEDROCK_COLUMNS.zip(values).to_h
    end
  end

  def daily_messages_and_sessions
    messages = []
    sessions = []
    @session_archive = []
    @messages_without_timestamp = 0

    scope = ConversationSession.where(updated_at: @range)
    scope = scope.where(account_id: @account_id) if @account_id
    scope.where("jsonb_array_length(conversation_history) > 0")
      .find_each do |session|
        daily = []
        Array(session.conversation_history).each do |raw|
          ts = parse_time(raw["ts"])
          unless ts
            @messages_without_timestamp += 1
            next
          end
          next unless @range.cover?(ts)

          archived = history_archive_row(session, raw, ts)
          unless field_turn_correlation?(raw["correlation_id"])
            @session_archive << archived if archive_visible?(session, raw)
          end
          next if @user_ids.any? && @user_ids.exclude?(integer_or_nil(raw["user_id"]))

          daily << archived
        end
        next if daily.empty?

        messages.concat(daily)
        sessions << {
          id: session.id,
          account_id: session.account_id,
          user_ids: daily.filter_map { |message| message[:user_id] }.uniq,
          active_entities: session.active_entities
        }
      end

    [ messages, sessions ]
  end

  def history_archive_row(session, raw, ts)
    row = {
      session_id: session.id,
      account_id: session.account_id,
      user_id: integer_or_nil(raw["user_id"]),
      correlation_id: raw["correlation_id"].presence,
      role: raw["role"],
      content: raw["content"].to_s,
      ts: ts
    }
    row[:full_content] = raw["full_content"].to_s if raw["full_content"].present?
    row[:full_content_truncated] = true if raw["full_content_truncated"] == true
    if raw.key?("prompt_reply")
      row[:prompt_reply] = raw["prompt_reply"].to_s
    end
    row[:prompt_reply_truncated] = true if raw["prompt_reply_truncated"] == true
    row
  end

  # Assistant rows often have no user_id. A user filter still keeps them when
  # the session itself belongs to that user. The metric filter above does not
  # change: gap counts stay on rows that carry the user id.
  def archive_visible?(session, raw)
    return true if @user_ids.empty?

    user_id = integer_or_nil(raw["user_id"])
    return true if @user_ids.include?(user_id)

    user_id.nil? && @user_ids.include?(session.user_id)
  end

  def attach_session_turns!(interactions, archive)
    rows = interactions.is_a?(Hash) ? interactions[:by_correlation] : nil
    return interactions unless rows.is_a?(Array)

    grouped = Array(archive).group_by { |message| message[:correlation_id].to_s }
    rows.each do |row|
      turns = grouped[row[:correlation_id].to_s]
      next if turns.blank?

      row[:session_turns] = turns.map { |turn| session_turn_export(turn) }
    end
    interactions
  end

  def session_archive_export
    Array(@session_archive).map do |row|
      session_turn_export(row).merge(
        session_id: row[:session_id],
        account_id: row[:account_id],
        user_id: row[:user_id],
        correlation_id: row[:correlation_id]
      )
    end
  end

  def session_turn_export(turn)
    exported = {
      role: turn[:role],
      content: turn[:content],
      ts: turn[:ts]&.iso8601
    }
    exported[:full_content] = turn[:full_content] if turn.key?(:full_content)
    exported[:full_content_truncated] = true if turn[:full_content_truncated]
    exported[:prompt_reply] = turn[:prompt_reply] if turn.key?(:prompt_reply)
    exported[:prompt_reply_truncated] = true if turn[:prompt_reply_truncated]
    exported[:provenance] = turn[:provenance] if turn[:provenance]
    exported[:content_sha256] = turn[:content_sha256] if turn[:content_sha256]
    exported[:recovered_from] = turn[:recovered_from] if turn[:recovered_from]
    exported
  end

  def merge_durable_archive!(rows)
    Array(rows).each do |row|
      next if field_turn_correlation?(row[:correlation_id])
      next unless archive_account_visible?(row)

      match = @session_archive.find { |existing| same_archive_message?(existing, row) }
      if match
        literal = row[:full_content].presence || row[:content].to_s
        current = match[:full_content].presence || match[:content].to_s
        if literal.length > current.length
          match[:full_content] = literal
        end
        match[:provenance] = row[:provenance]
        match[:content_sha256] = row[:content_sha256]
        match[:recovered_from] = row[:recovered_from] if row[:recovered_from]
      else
        @session_archive << row
      end
    end
  end

  def same_archive_message?(left, right)
    return false unless left[:session_id] == right[:session_id]
    return false unless left[:correlation_id].to_s == right[:correlation_id].to_s
    return false unless left[:role].to_s == right[:role].to_s

    first = left[:full_content].presence || left[:content].to_s
    second = right[:full_content].presence || right[:content].to_s
    return false if first.blank? || second.blank?

    first == second || first.start_with?(second) || second.start_with?(first)
  end

  def archive_account_visible?(row)
    return true if @user_ids.empty?

    @user_ids.include?(row[:user_id]) || row[:user_id].nil?
  end

  def attach_durable_dialogue!(interactions)
    turns = Array(@durable_package && @durable_package[:turns])
    indexed = turns.index_by { |turn| turn[:correlation_id].to_s }
    rows = interactions.is_a?(Hash) ? interactions[:by_correlation] : nil
    return unless rows.is_a?(Array)

    rows.each do |row|
      turn = indexed[row[:correlation_id].to_s]
      next unless turn

      question = turn.dig(:technician_message, :text)
      answer = turn.dig(:technical_response, :text)
      row[:question] = question if question.present? && row[:question].blank?
      row[:answer] = answer if answer.present?
      row[:durable_trace] = turn
      row[:uncaptured_fields] = turn[:uncaptured_fields]
    end
  end

  def attach_field_publication_to_traces!
    by_correlation = Array(@field_case_threads).each_with_object({}) do |thread, index|
      thread[:turns].each { |turn| index[[ thread[:account_id], turn[:correlation_id] ]] = turn }
    end
    Array(@durable_package[:turns]).each do |trace|
      turn = by_correlation[[ trace[:account_id], trace[:correlation_id] ]]
      next unless turn

      trace[:field_case_id] = turn[:field_case_id]
      trace[:field_turn_id] = turn[:field_turn_id]
      trace[:publication] = trace.fetch(:publication, {}).merge(
        published_to_history: turn[:status] == "completed", provenance: "field_turn"
      )
      trace[:technical_response] = trace.fetch(:technical_response, {}).merge(
        text: turn[:published_text], citations: turn[:citations], provenance: "field_turn",
        published_to_history: turn[:status] == "completed"
      )
      trace[:technical_response][:spoken] = turn[:spoken]
      trace[:voice] = turn[:voice]
    end
  end

  # field_turns is the published dialogue. A durable assistant row must not
  # replace that text when both exist for the same correlation.
  def attach_field_answers!(interactions)
    rows = interactions.is_a?(Hash) ? interactions[:by_correlation] : nil
    return unless rows.is_a?(Array)

    indexed = Array(@field_case_threads).flat_map { |thread| thread[:turns] }
      .index_by { |turn| turn[:correlation_id].to_s }
    rows.each do |row|
      turn = indexed[row[:correlation_id].to_s]
      next unless turn

      row[:question] = turn[:message]
      row[:answer] = turn[:published_text]
      row[:citations] = turn[:citations]
      row[:attachment] = turn[:attachment] if turn[:attachment].present?
      row[:field_case_id] = turn[:field_case_id]
      row[:field_turn_id] = turn[:field_turn_id]
      row[:attempt] = turn[:attempt]
    end
  end

  def field_turn_correlation?(value)
    token = value.to_s
    return false if token.blank?

    @field_turn_correlations&.include?(token)
  end

  def read_log_data
    PilotTelemetryReader.new(
      source: @usage_log_path,
      range: @range,
      user_ids: @user_ids,
      roles_declared: @roles,
      account_id: @account_id
    ).read
  end

  def totals(rows, pilot_events)
    cache = cache_metrics(pilot_events)
    {
      rag_llm_calls: rows.count { |row| query_row?(row) && !visual_row?(row) },
      semantic_llm_calls: rows.count { |row| row[:source] == "semantic_analysis" },
      visual_llm_calls: rows.count { |row| visual_row?(row) },
      photo_cache_hits: cache[:hits],
      visual_llm_calls_avoided: cache[:avoided],
      photo_cache_hit_rate: cache[:hit_rate],
      input_tokens: rows.sum { |row| row[:input_tokens].to_i },
      output_tokens: rows.sum { |row| row[:output_tokens].to_i },
      attributed_cost_usd: rows.sum { |row| row_cost(row) }.round(6),
      provider_usage_usd: rows.select { |row| row[:token_source] == "provider_usage" }
        .sum { |row| row_cost(row) }.round(6),
      estimated_usd: rows.select { |row| row[:token_source] == "estimated" }
        .sum { |row| row_cost(row) }.round(6),
      estimated_cost_avoided: cache[:estimated_cost_avoided]
    }
  end

  def cost_authority(rows)
    utc_dates = (@range.begin.utc.to_date..@range.end.utc.to_date).to_a
    reconciled = BedrockDailyCost.for_utc_day(utc_dates)
    reconciled_dates = reconciled.distinct.pluck(:utc_date)
    missing_dates = utc_dates - reconciled_dates
    direct_by_channel = rows.group_by do |row|
      LlmUsageChannel.for(
        model_id: row[:model_id],
        source: row[:source],
        user_query: row[:user_query]
      )
    end.select { |channel, _group| channel.to_s.match?(/\Aanthropic_.+_direct\z/) }
    reconciliation_status = if missing_dates.empty?
      "reconciled"
    elsif missing_dates.size == utc_dates.size
      "pending_reconciliation"
    else
      "partially_reconciled"
    end

    {
      reconciled_bedrock_usd: reconciled.sum(:cost_usd).to_f.round(6),
      status: reconciliation_status,
      missing_utc_dates: missing_dates.map(&:iso8601),
      scope: "platform_wide_all_accounts",
      utc_day_overlap: utc_day_overlap,
      anthropic_direct: {
        scope: "cohort_attributed",
        attributed_cost_usd: direct_by_channel.values.flatten.sum { |row| row_cost(row) }.round(6),
        by_channel: direct_by_channel.transform_keys(&:to_s).transform_values do |group|
          group.sum { |row| row_cost(row) }.round(6)
        end
      }
    }
  end

  def utc_day_overlap
    first_day = @range.begin.utc.to_date
    last_day = @range.end.utc.to_date
    full_days = Time.utc(first_day.year, first_day.month, first_day.day)..
      Time.utc(last_day.year, last_day.month, last_day.day).end_of_day
    @range.begin.utc == full_days.begin && @range.end.utc == full_days.end ? "full" : "partial"
  end

  def volume_by_source(rows)
    rows.group_by { |row| row[:source] }.map do |source, group|
      latencies = group.filter_map { |row| row[:latency_ms] }
      {
        source: source,
        count: group.size,
        input_tokens: group.sum { |row| row[:input_tokens].to_i },
        output_tokens: group.sum { |row| row[:output_tokens].to_i },
        attributed_cost_usd: group.sum { |row| row_cost(row) }.round(6),
        average_latency_ms: latencies.empty? ? nil : (latencies.sum.to_f / latencies.size).round(1)
      }
    end.sort_by { |row| row[:source].to_s }
  end

  def query_latency_by_route(rows)
    rows.select { |row| query_row?(row) }
      .group_by { |row| row[:route] }
      .transform_values do |group|
        values = group.filter_map { |row| row[:latency_ms] }.sort
        { count: group.size, p50_ms: percentile(values, 50), p95_ms: percentile(values, 95), max_ms: values.max }
      end
  end

  def model_usage(rows)
    rows.group_by { |row| row[:model_id].presence || "unknown" }.map do |model, group|
      {
        model: model,
        calls: group.size,
        input_tokens: group.sum { |row| row[:input_tokens].to_i },
        output_tokens: group.sum { |row| row[:output_tokens].to_i },
        attributed_cost_usd: group.sum { |row| row_cost(row) }.round(6)
      }
    end.sort_by { |entry| entry[:model] }
  end

  def route_usage(rows)
    rows.group_by { |row| row[:route].presence || "unknown" }.map do |route, group|
      {
        route: route,
        calls: group.size,
        input_tokens: group.sum { |row| row[:input_tokens].to_i },
        output_tokens: group.sum { |row| row[:output_tokens].to_i },
        attributed_cost_usd: group.sum { |row| row_cost(row) }.round(6)
      }
    end.sort_by { |entry| entry[:route] }
  end

  # Internal Retrieve calls (Rag::AmbiguousModelResponder / Rag::DeterministicRenderer
  # / WarmBedrockKbJob) are traced via PilotUsageLog, not bedrock_queries rows — see
  # AGENTS.md "Cost (Anthropic API and Bedrock)". Derived from the already-parsed pilot events, so
  # this never touches query_row?/visual_row? or the totals they feed.
  def internal_calls(pilot_events)
    {
      kb_retrieve: internal_call_stats(pilot_events, "kb_retrieve", track_filter: true),
      kb_warm_ping: internal_call_stats(pilot_events, "kb_warm_ping", track_filter: false)
    }
  end

  def internal_call_stats(pilot_events, event_name, track_filter:)
    group = pilot_events.select { |event| event[:event] == event_name }
    latencies = group.filter_map { |event| event[:latency_ms] }
    stats = {
      count: group.size,
      avg_latency_ms: latencies.empty? ? nil : (latencies.sum.to_f / latencies.size).round(1)
    }
    if track_filter
      stats[:filtered_share] =
        group.empty? ? nil : (group.count { |event| event[:filter_applied] == true }.to_f / group.size).round(4)
    end
    stats
  end

  def interaction_trace(rows, pilot_events, quality_records)
    quality_by_correlation = quality_records.group_by { |record| record[:correlation_id].presence }
    real_calls = rows.map do |row|
      {
        kind: "real_llm_call",
        llm_call: true,
        account_id: integer_or_nil(row[:account_id]),
        user_id: integer_or_nil(row[:user_id]),
        conversation_session_id: integer_or_nil(row[:conversation_session_id]),
        correlation_id: row[:correlation_id],
        route: row[:route],
        model: row[:model_id],
        cache_status: visual_row?(row) ? "miss" : nil,
        input_tokens: row[:input_tokens].to_i,
        output_tokens: row[:output_tokens].to_i,
        attributed_cost_usd: row_cost(row).round(6),
        estimated_cost_avoided: 0,
        latency_ms: row[:latency_ms],
        rag_sources: source_references(quality_by_correlation[row[:correlation_id].presence]),
        occurred_at: row[:created_at]&.iso8601
      }
    end
    cache_reuse = pilot_events.select do |event|
      event[:event] == "photo_completed" && event[:cache_status] == "hit"
    end.map do |event|
      avoided = pilot_events.find do |candidate|
        candidate[:event] == "visual_llm_call_avoided" &&
          candidate[:correlation_id] == event[:correlation_id]
      end
      {
        kind: "photo_cache_reuse",
        llm_call: false,
        account_id: integer_or_nil(event[:account_id]),
        user_id: integer_or_nil(event[:user_id]),
        conversation_session_id: integer_or_nil(event[:conversation_session_id]),
        correlation_id: event[:correlation_id],
        route: event[:route],
        model: event[:model],
        cache_status: "hit",
        input_tokens: 0,
        output_tokens: 0,
        avoided_input_tokens: event[:input_tokens].to_i,
        avoided_output_tokens: event[:output_tokens].to_i,
        attributed_cost_usd: 0,
        estimated_cost_avoided: avoided&.dig(:estimated_cost_avoided).to_f.round(6),
        latency_ms: event[:original_latency_ms].present? ? integer_or_nil(event[:latency_ms]) : nil,
        original_llm_latency_ms: integer_or_nil(event[:original_latency_ms] || event[:latency_ms]),
        rag_sources: {},
        occurred_at: event[:ts]
      }
    end

    (real_calls + cache_reuse).sort_by { |entry| parse_time(entry[:occurred_at]) || Time.zone.at(0) }
  end

  def user_reports(rows, pilot_events, quality_records, messages)
    user_ids = (
      rows.filter_map { |row| integer_or_nil(row[:user_id]) } +
      pilot_events.filter_map { |event| integer_or_nil(event[:user_id]) } +
      messages.filter_map { |message| message[:user_id] }
    ).uniq
    emails = User.where(id: user_ids).pluck(:id, :email).to_h
    ids_with_unattributed = user_ids + ([ nil ] if rows.any? { |row| row[:user_id].nil? } || messages.any? { |m| m[:user_id].nil? }).to_a

    ids_with_unattributed.uniq.map do |user_id|
      user_rows = rows.select { |row| integer_or_nil(row[:user_id]) == user_id }
      events = pilot_events.select { |event| integer_or_nil(event[:user_id]) == user_id }
      quality = quality_records.select { |record| integer_or_nil(record[:user_id]) == user_id }
      user_messages = messages.select { |message| message[:user_id] == user_id }
      latencies = user_rows.filter_map { |row| row[:latency_ms] }.sort
      photo_latencies = events
        .select do |event|
          event[:event] == "photo_completed" &&
            (event[:cache_status] != "hit" || event[:original_latency_ms].present?)
        end
        .filter_map { |event| integer_or_nil(event[:latency_ms]) }.sort
      gaps = knowledge_gap_signals(user_messages)
      cache = cache_metrics(events)
      {
        user_id: user_id,
        label: user_id ? emails[user_id] : "unattributed",
        account_ids: (
          user_rows.filter_map { |row| integer_or_nil(row[:account_id]) } +
          events.filter_map { |event| integer_or_nil(event[:account_id]) } +
          user_messages.filter_map { |message| message[:account_id] }
        ).uniq,
        conversation_session_ids: (
          user_rows.filter_map { |row| integer_or_nil(row[:conversation_session_id]) } +
          events.filter_map { |event| integer_or_nil(event[:conversation_session_id]) } +
          user_messages.filter_map { |message| message[:session_id] }
        ).uniq,
        correlation_ids: (
          user_rows.filter_map { |row| row[:correlation_id].presence } +
          events.filter_map { |event| event[:correlation_id].presence }
        ).uniq,
        queries: user_rows.count { |row| query_row?(row) && !visual_row?(row) },
        photo_requests: user_rows.count { |row| visual_row?(row) } + cache[:hits].to_i,
        visual_llm_calls: user_rows.count { |row| visual_row?(row) },
        photo_cache_hits: cache[:hits],
        visual_llm_calls_avoided: cache[:avoided],
        input_tokens: user_rows.sum { |row| row[:input_tokens].to_i },
        output_tokens: user_rows.sum { |row| row[:output_tokens].to_i },
        attributed_cost_usd: user_rows.sum { |row| row_cost(row) }.round(6),
        estimated_cost_avoided: cache[:estimated_cost_avoided],
        models: model_usage(user_rows),
        routes: route_usage(user_rows),
        rag_sources: source_references(quality),
        photo_insights: photo_insights(events),
        latency_p50_ms: percentile(latencies, 50),
        latency_p95_ms: percentile(latencies, 95),
        photo_delivery_latency_p50_ms: percentile(photo_latencies, 50),
        photo_delivery_latency_p95_ms: percentile(photo_latencies, 95),
        active_days: active_days(user_rows, events, user_messages),
        errors: @usage_log_path ? events.count { |event| event[:event] == "photo_failed" } : nil,
        data_not_available: gaps[:data_not_available_count],
        require_field_verification: gaps[:require_field_verification_count],
        reformulations: gaps[:reformulation_count]
      }
    end.sort_by { |row| [ row[:user_id].nil? ? 1 : 0, row[:label].to_s ] }
  end

  def account_reports(rows, pilot_events, quality_records, messages)
    account_ids = (
      rows.filter_map { |row| integer_or_nil(row[:account_id]) } +
      pilot_events.filter_map { |event| integer_or_nil(event[:account_id]) } +
      messages.filter_map { |message| message[:account_id] }
    ).uniq
    names = Account.where(id: account_ids).pluck(:id, :display_name).to_h

    account_ids.map do |account_id|
      account_rows = rows.select { |row| integer_or_nil(row[:account_id]) == account_id }
      events = pilot_events.select { |event| integer_or_nil(event[:account_id]) == account_id }
      quality = quality_records.select { |record| integer_or_nil(record[:account_id]) == account_id }
      account_messages = messages.select { |message| message[:account_id] == account_id }
      cache = cache_metrics(events)
      latencies = account_rows.filter_map { |row| row[:latency_ms] }.sort
      {
        account_id: account_id,
        account_name: names[account_id],
        active_users: (
          account_rows.filter_map { |row| integer_or_nil(row[:user_id]) } +
          events.filter_map { |event| integer_or_nil(event[:user_id]) } +
          account_messages.filter_map { |message| message[:user_id] }
        ).uniq.size,
        correlation_ids: (
          account_rows.filter_map { |row| row[:correlation_id].presence } +
          events.filter_map { |event| event[:correlation_id].presence }
        ).uniq,
        total_queries: account_rows.count { |row| query_row?(row) && !visual_row?(row) },
        total_photo_requests: account_rows.count { |row| visual_row?(row) } + cache[:hits].to_i,
        visual_llm_calls: account_rows.count { |row| visual_row?(row) },
        photo_cache_hits: cache[:hits],
        photo_cache_misses: cache[:misses],
        photo_cache_hit_rate: cache[:hit_rate],
        visual_llm_calls_avoided: cache[:avoided],
        unique_photo_digests: cache[:unique_digests],
        input_tokens: account_rows.sum { |row| row[:input_tokens].to_i },
        output_tokens: account_rows.sum { |row| row[:output_tokens].to_i },
        attributed_cost_usd: account_rows.sum { |row| row_cost(row) }.round(6),
        estimated_cost_avoided: cache[:estimated_cost_avoided],
        models: model_usage(account_rows),
        routes: route_usage(account_rows),
        latency_p50_ms: percentile(latencies, 50),
        latency_p95_ms: percentile(latencies, 95),
        photo_error_rate: photo_error_rate(events),
        rag_sources: source_references(quality),
        photo_insights: photo_insights(events)
      }
    end.sort_by { |row| row[:account_id] }
  end

  def adoption_signals(rows, pilot_events, messages, sessions)
    cache = cache_metrics(pilot_events)
    {
      active_users: (
        rows.filter_map { |row| integer_or_nil(row[:user_id]) } +
        pilot_events.filter_map { |event| integer_or_nil(event[:user_id]) } +
        messages.filter_map { |message| message[:user_id] }
      ).uniq.size,
      active_accounts: (
        rows.filter_map { |row| integer_or_nil(row[:account_id]) } +
        pilot_events.filter_map { |event| integer_or_nil(event[:account_id]) } +
        messages.filter_map { |message| message[:account_id] }
      ).uniq.size,
      sessions: sessions.size,
      user_messages: messages.count { |message| message[:role] == "user" },
      assistant_messages: messages.count { |message| message[:role] == "assistant" },
      rag_llm_calls: rows.count { |row| query_row?(row) && !visual_row?(row) },
      photo_requests: rows.count { |row| visual_row?(row) } + cache[:hits].to_i
    }
  end

  # Single source of truth for the tracking contract (docs/rag/plan_tracking_piloto_2026-08-04.md):
  # one row per distinct correlation_id in `interaction_completed`, never one row
  # per billable Bedrock call.
  def interactions(rows, pilot_events, quality_records, audit_records)
    events = pilot_events.select { |event| event[:event] == "interaction_completed" }
    return { status: "logs_not_available" } if events.empty?

    by_correlation = events.group_by { |event| event[:correlation_id].presence }
                            .reject { |correlation_id, _group| correlation_id.nil? }
    representative = by_correlation.transform_values(&:first).values

    total = representative.size
    attributed = rows.select { |row| query_row?(row) && by_correlation.key?(row[:correlation_id]) }
    user_ids = representative.filter_map { |event| integer_or_nil(event[:user_id]) }
    returning_users = interaction_returning_users(representative)
    repeat_questions = interaction_repeat_questions(representative)
    by_outcome = representative.group_by { |event| event[:outcome] }.transform_values(&:size)
    failures = representative.select { |event| event[:outcome] == "failed" }

    {
      status: "available",
      total: total,
      by_outcome: by_outcome,
      llm_calls_attributed: attributed.size,
      llm_calls_in_range: rows.count { |row| query_row?(row) },
      zero_llm_call_interactions: by_correlation.keys.count do |correlation_id|
        attributed.none? { |row| row[:correlation_id] == correlation_id }
      end,
      contract_checks: {
        single_terminal_event_per_interaction: by_correlation.values.all? { |group| group.size == 1 },
        outcomes_valid: (by_outcome.keys - VALID_OUTCOMES).empty?,
        failures_fully_traced: failures.all? { |failure| failure[:stage].present? && failure[:error_class].present? }
      },
      verification: {
        status: "REQUIRES_HUMAN_REVIEW",
        fields: %w[correct_answer resolved technician_helpfulness]
      },
      by_correlation: interaction_rows(by_correlation, rows, pilot_events, quality_records, audit_records),
      active_users: user_ids.uniq.size,
      users_with_multiple_days: returning_users,
      returning_users: returning_users,
      repeated_questions_count: repeat_questions.size,
      top_repeated_questions: repeat_questions.sort_by { |_key, count| -count }.first(10).map do |(user_id, question_sha256), count|
        { user_id: user_id, question_sha256: question_sha256, count: count }
      end,
      failures: failures.map do |event|
        {
          correlation_id: event[:correlation_id],
          route: event[:route],
          stage: event[:stage],
          error_class: event[:error_class]
        }
      end,
      unattributed_count: representative.count { |event| integer_or_nil(event[:user_id]).nil? }
    }
  end

  def interaction_rows(by_correlation, rows, pilot_events, quality_records, audit_records)
    routes = pilot_events.select { |event| event[:event] == "evidence_route" }
      .group_by { |event| event[:correlation_id].presence }
    contexts = pilot_events.select { |event| event[:event] == "evidence_route_context" }
      .group_by { |event| event[:correlation_id].presence }
    quality = quality_records.group_by { |record| record[:correlation_id].presence }
    audits = audit_records.group_by { |record| record[:correlation_id].presence }
    calls = rows.select { |row| query_row?(row) }
      .group_by { |row| row[:correlation_id].presence }

    by_correlation.map do |correlation_id, terminal_events|
      terminal = terminal_events.first
      route = Array(routes[correlation_id]).first || {}
      context = Array(contexts[correlation_id])
      quality_record = Array(quality[correlation_id]).first || {}
      audit = Array(audits[correlation_id])
      call_rows = Array(calls[correlation_id])
      result = {
        correlation_id: correlation_id,
        occurred_at: terminal[:ts],
        account_id: integer_or_nil(terminal[:account_id]),
        user_id: integer_or_nil(terminal[:user_id]),
        conversation_session_id: integer_or_nil(terminal[:conversation_session_id]),
        outcome: terminal[:outcome],
        route: terminal[:route],
        stage: terminal[:stage],
        error_class: terminal[:error_class],
        question_sha256: terminal[:question_sha256],
        generation_mode: terminal[:generation_mode].presence || route[:generation_mode],
        stages: {
          retrieval_ms: route[:retrieval_ms],
          expansion_ms: route[:expansion_ms],
          local_ms: route[:local_ms],
          generation_ms: route[:generation_ms]
        },
        documents: context.filter_map { |event| event[:document_id].presence }.uniq,
        pages: context.filter_map { |event| event[:page].presence }.uniq,
        section_identities: context.filter_map { |event| event[:section_identity].presence }.uniq,
        evidence_present: quality_record[:evidence_present],
        citations_count: quality_record[:citations_count].to_i,
        citation_titles: Array(quality_record[:citation_titles]).compact_blank,
        retrieved_chunks: quality_record[:chunk_count].to_i,
        models: call_rows.filter_map { |row| row[:model_id].presence }.uniq,
        input_tokens: call_rows.sum { |row| row[:input_tokens].to_i },
        output_tokens: call_rows.sum { |row| row[:output_tokens].to_i },
        attributed_cost_usd: call_rows.sum { |row| row_cost(row) }.round(6),
        llm_calls: call_rows.map do |row|
          {
            model: row[:model_id],
            input_tokens: row[:input_tokens].to_i,
            output_tokens: row[:output_tokens].to_i,
            token_source: row[:token_source],
            latency_ms: row[:latency_ms],
            attributed_cost_usd: row_cost(row).round(6)
          }
        end,
        correct_answer: nil,
        resolved: nil,
        technician_helpfulness: nil
      }
      companion = field_companion_trace(correlation_id, pilot_events)
      result[:field_companion] = companion if companion
      if @include_raw_questions
        result[:question] = quality_record[:question]
        result[:answer_snippet] = quality_record[:answer_snippet]
        interaction_audit = audit.find { |record| record[:type] == "interaction" }
        if interaction_audit
          result[:audit] = {
            question: interaction_audit[:question],
            answer: interaction_audit[:answer],
            answer_length: interaction_audit[:answer_length].to_i,
            citations: Array(interaction_audit[:citations]),
            chunks: audit.select { |record| record[:type] == "chunk" }.map do |record|
              record.slice(:document, :page, :section_identity, :chunk_sha256, :text, :truncated)
            end
          }
        end
      end
      result
    end.sort_by { |row| row[:correlation_id] }
  end

  def field_companion_trace(correlation_id, pilot_events)
    indexed = []
    pilot_events.each_with_index do |event, index|
      next unless event[:correlation_id].presence == correlation_id

      indexed << [ event, index ]
    end
    ordered = indexed.sort_by { |event, index| [ event[:ts].to_s, index ] }.map(&:first)
    return nil if ordered.empty?

    trace = { execution_path: ordered.filter_map { |event| event[:event].presence } }
    interpreter = ordered.find { |event| event[:event] == "turn_interpreter" }
    if interpreter
      trace[:episode_id] = interpreter[:episode_id] if interpreter[:episode_id].present?
      trace[:interpreter_move] = interpreter[:interpreter_move] if interpreter[:interpreter_move].present?
      trace[:interpreter_assertions] = interpreter[:interpreter_assertions] if interpreter[:interpreter_assertions].present?
      trace[:field_rejections] = interpreter[:field_rejections] if interpreter[:field_rejections].present?
      if interpreter[:goal_text].present?
        goal = { text: interpreter[:goal_text] }
        goal[:source_correlation_id] = interpreter[:goal_source_correlation_id] if interpreter[:goal_source_correlation_id].present?
        trace[:goal] = goal
      end
    end
    trace[:episode_id] ||= ordered.filter_map { |event| event[:episode_id].presence }.last
    copy_turn_delta!(trace, ordered)
    copy_generation_context!(trace, ordered)

    photo = field_companion_photo(ordered)
    trace[:photo] = photo if photo
    visual = field_companion_visual(ordered)
    trace[:visual_identity] = visual if visual
    promotions = ordered.select { |event| event[:event] == "identity_promotion" }
    if promotions.any?
      trace[:identity_promotions] = promotions.map { |event| field_companion_promotion(event) }
    end
    scope = ordered.reverse.find { |event| event[:event] == "document_identity_scope" }
    trace[:document_identity_scope] = field_companion_scope(scope) if scope
    retrieval = field_companion_retrieval(scope)
    trace[:retrieval_identity] = retrieval if retrieval
    open = ordered.reverse.find { |event| event[:event] == "open_retrieval" }
    if open
      open_trace = { result: open[:result] }
      open_trace[:outcome_reason] = open[:outcome_reason] if open[:outcome_reason].present?
      trace[:open_retrieval] = open_trace
    end
    retrieve = ordered.reverse.find { |event| event[:event] == "kb_retrieve" }
    if retrieve
      trace[:retrieval] = {
        results_count: retrieve[:results_count],
        rejected_result_count: retrieve[:rejected_result_count]
      }
    end
    stale = ordered.select { |event| event[:event] == "stale_case_write_dropped" }
    if stale.any?
      trace[:stale_case_writes] = stale.map { |event|
        {
          writer: event[:writer],
          expected_episode_id: event[:expected_episode_id],
          episode_id: event[:episode_id].presence || event[:current_episode_id]
        }
      }
    end
    trace
  end

  def field_companion_photo(ordered)
    continuity = ordered.find { |event| event[:event] == "photo_continuity" }
    reused = ordered.find { |event| event[:event] == "photo_observation_reused" }
    reread = ordered.find { |event| event[:event] == "photo_observation_reread" }
    acceptance = ordered.reverse.find { |event| event[:event] == "photo_observation_acceptance" }
    return nil unless continuity || reused || reread || acceptance

    photo = {}
    photo[:field_photo_id] = (reused || acceptance || continuity)&.dig(:field_photo_id)
    photo[:active_photo_id] = continuity&.dig(:active_photo_id)
    photo[:relevance_to_goal] = (reused || acceptance)&.dig(:relevance_to_goal)
    photo[:continuity_action] = continuity&.dig(:continuity_action)
    photo[:vision] = if reused && reread.nil?
      "reused"
    elsif reread || acceptance
      "called"
    end
    photo.compact.presence
  end

  def field_companion_visual(ordered)
    source = ordered.reverse.find { |event|
      %w[photo_observation_reused photo_observation_acceptance].include?(event[:event]) &&
        (event[:manufacturer].present? || event[:model].present?)
    }
    return nil unless source

    {
      manufacturer: source[:manufacturer],
      model: source[:model],
      persistence: "observation"
    }.compact
  end

  def field_companion_promotion(event)
    {
      result: event[:result],
      outcome_reason: event[:outcome_reason],
      relevance_to_goal: event[:relevance_to_goal],
      identity_before: event[:identity_before],
      identity_after: event[:identity_after],
      identity_conflict: event[:identity_conflict]
    }.compact
  end

  def field_companion_scope(event)
    scope = {
      result: event[:result],
      outcome_reason: event[:outcome_reason],
      scope_needles: event[:scope_needles],
      identity_conflict: event[:identity_conflict],
      manufacturer: event[:manufacturer],
      model: event[:model],
      identity_after: event[:identity_after]
    }.compact
    scope[:results_count] = event[:results_count] unless event[:results_count].nil?
    scope[:contexts_delivered] = event[:contexts_delivered] unless event[:contexts_delivered].nil?
    scope
  end

  def copy_turn_delta!(trace, ordered)
    turns = ordered.select { |event| event[:event] == "field_companion_turn" }
    source = turns.find { |event| event[:result].to_s != "assistant" } || turns.first
    return if source.nil?

    %i[
      episode_fields_changed state_before_sha256 state_after_sha256
      query_components original_sha256 effective_sha256
    ].each do |key|
      trace[key] = source[key] unless source[key].nil?
    end
  end

  def copy_generation_context!(trace, ordered)
    terminal = ordered.reverse.find { |event| event[:event] == "interaction_completed" }
    return if terminal.nil?

    trace[:generation_context] = terminal[:generation_context] if terminal[:generation_context].present?
    trace[:generation_prompt_chars] = terminal[:generation_prompt_chars] unless terminal[:generation_prompt_chars].nil?
    trace[:context_truncated] = terminal[:context_truncated] unless terminal[:context_truncated].nil?
  end

  def field_companion_retrieval(scope)
    return nil if scope.nil? || scope[:identity_after].blank? || scope[:identity_after] == "none"

    {
      identity_after: scope[:identity_after],
      manufacturer: scope[:manufacturer],
      model: scope[:model]
    }.compact
  end

  def interaction_returning_users(representative_events)
    by_user_day = representative_events.filter_map do |event|
      user_id = integer_or_nil(event[:user_id])
      ts = parse_time(event[:ts])
      [ user_id, ts.to_date ] if user_id && ts
    end.uniq
    by_user_day.group_by { |(user_id, _day)| user_id }.count { |_user_id, days| days.size >= 2 }
  end

  # Nil question_sha256 (photo/visual_query interactions carry none — Fase 1
  # note #3) must never collide with each other under the same key.
  def interaction_repeat_questions(representative_events)
    representative_events
      .select { |event| event[:question_sha256].presence }
      .group_by { |event| [ integer_or_nil(event[:user_id]), event[:question_sha256] ] }
      .transform_values(&:size)
      .select { |_key, count| count > 1 }
  end

  def evidence_quality(records)
    return { status: "logs_not_available", records: nil } if records.empty?

    result = {
      status: "available",
      records: records.size,
      evidence_present: records.count { |record| record[:evidence_present] == true },
      evidence_missing: records.count { |record| record[:evidence_present] == false },
      citations: records.sum { |record| record[:citations_count].to_i },
      source_references: records.sum { |record| source_references([ record ]).values.sum },
      referenced_documents: source_references(records),
      retrieved_chunks: records.sum { |record| record[:chunk_count].to_i },
      by_account: records.group_by { |record| integer_or_nil(record[:account_id]) }.map do |account_id, group|
        {
          account_id: account_id,
          records: group.size,
          evidence_present: group.count { |record| record[:evidence_present] == true },
          referenced_documents: source_references(group)
        }
      end,
      by_user: records.group_by { |record| integer_or_nil(record[:user_id]) }.map do |user_id, group|
        {
          user_id: user_id,
          records: group.size,
          evidence_present: group.count { |record| record[:evidence_present] == true },
          referenced_documents: source_references(group)
        }
      end
    }
    result[:recent_questions] = recent_questions(records) if @include_raw_questions
    result
  end

  # Opt-in only (`include_raw_questions:`). [RAG_QUALITY] already carries real
  # question text (BedrockRagService#log_quality_signal truncates to 300 chars)
  # unlike interaction_completed, which hashes the question before it is ever
  # logged (RagController#ask). Text-route queries only — photo/visual queries
  # never emit a [RAG_QUALITY] line.
  def recent_questions(records)
    records
      .sort_by { |record| parse_time(record[:ts]) || Time.zone.at(0) }
      .last(RECENT_QUESTIONS_LIMIT)
      .reverse
      .map do |record|
        {
          correlation_id: record[:correlation_id],
          account_id: integer_or_nil(record[:account_id]),
          user_id: integer_or_nil(record[:user_id]),
          occurred_at: record[:ts],
          question: record[:question],
          evidence_present: record[:evidence_present],
          citations_count: record[:citations_count].to_i
        }
      end
  end

  def knowledge_gap_signals(messages)
    assistants = messages.select { |message| message[:role] == "assistant" }
    absence_questions = []
    assistants.each do |assistant|
      marker = ABSENCE_PATTERNS.find { |_key, pattern| assistant[:content].match?(pattern) }&.first
      next unless marker

      previous = messages.select do |message|
        message[:session_id] == assistant[:session_id] && message[:role] == "user" && message[:ts] <= assistant[:ts]
      end.max_by { |message| message[:ts] }
      absence_questions << {
        account_id: assistant[:account_id],
        user_id: assistant[:user_id] || previous&.dig(:user_id),
        session_id: assistant[:session_id],
        correlation_id: assistant[:correlation_id] || previous&.dig(:correlation_id),
        marker: marker.to_s.upcase,
        question: previous&.dig(:content),
        answered_at: assistant[:ts]&.iso8601
      }
    end

    {
      data_not_available_count: assistants.count { |message| message[:content].match?(ABSENCE_PATTERNS[:data_not_available]) },
      require_field_verification_count: assistants.count { |message| message[:content].match?(ABSENCE_PATTERNS[:require_field_verification]) },
      reformulation_count: reformulation_count(messages),
      absence_questions: absence_questions.first(50)
    }
  end

  def reformulation_count(messages)
    messages.select { |message| message[:role] == "user" }
      .group_by { |message| [ message[:session_id], message[:user_id] ] }
      .sum do |_key, group|
        group.sort_by { |message| message[:ts] }.each_cons(2).count do |first, second|
          next false unless (second[:ts] - first[:ts]) < REFORMULATION_WINDOW

          useful = messages.any? do |candidate|
            candidate[:session_id] == first[:session_id] &&
              candidate[:role] == "assistant" &&
              candidate[:ts] > first[:ts] && candidate[:ts] < second[:ts] &&
              ABSENCE_PATTERNS.values.none? { |pattern| candidate[:content].match?(pattern) }
          end
          !useful
        end
      end
  end

  def evidence_route_summary(pilot_events)
    routes = pilot_events.select { |event| event[:event] == "evidence_route" }
    return { status: "logs_not_available" } if routes.empty?

    outcomes = routes.group_by { |route| route[:outcome] }.transform_values(&:size)
    generation_modes = routes.group_by { |route| route[:generation_mode] }.transform_values(&:size)
    latencies = routes.filter_map { |route| route[:retrieval_ms].to_i }
    expansion_ms = routes.filter_map { |route| route[:expansion_ms].to_i }
    local_ms = routes.filter_map { |route| route[:local_ms].to_i }
    generation_ms = routes.filter_map { |route| route[:generation_ms].to_i }
    tokens_in = routes.sum { |r| route_token_count(r, :generation_input_tokens, :input_tokens) }
    tokens_out = routes.sum { |r| route_token_count(r, :generation_output_tokens, :output_tokens) }

    {
      status: "available",
      responses_by_outcome: outcomes,
      responses_by_generation_mode: generation_modes,
      abstention_rate: routes.count { |r| r[:outcome] == "abstained" }.to_f / [ routes.size, 1 ].max,
      ambiguity_detected_count: routes.count { |r| r[:ambiguity_detected] == true },
      latency_stages: {
        retrieval_ms: { p50: percentile(latencies.sort, 50), p95: percentile(latencies.sort, 95), max: latencies.max },
        expansion_ms: { p50: percentile(expansion_ms.sort, 50), p95: percentile(expansion_ms.sort, 95), max: expansion_ms.max },
        local_ms: { p50: percentile(local_ms.sort, 50), p95: percentile(local_ms.sort, 95), max: local_ms.max },
        generation_ms: { p50: percentile(generation_ms.sort, 50), p95: percentile(generation_ms.sort, 95), max: generation_ms.max }
      },
      tokens_in: tokens_in,
      tokens_out: tokens_out,
      avg_tokens_in_per_query: (tokens_in.to_f / routes.size).round(1),
      avg_tokens_out_per_query: (tokens_out.to_f / routes.size).round(1)
    }
  end

  # EvidenceSelectionTelemetry.log_route emits generation_input_tokens/generation_output_tokens;
  # input_tokens/output_tokens is a fallback for evidence_route log lines written before that
  # emitter existed, never a key the current emitter uses.
  def route_token_count(route, key, legacy_key)
    (route[key] || route[legacy_key]).to_i
  end

  def traceability(pilot_events)
    contexts = pilot_events.select { |event| event[:event] == "evidence_route_context" }
    return { status: "logs_not_available" } if contexts.empty?

    by_correlation = contexts.group_by { |event| event[:correlation_id].presence }
    by_correlation.reject { |k, _v| k.nil? }.map do |correlation_id, chunks|
      pages = chunks.filter_map { |chunk| chunk[:page].presence }.uniq
      section_identities = chunks.filter_map { |chunk| chunk[:section_identity].presence }.uniq
      {
        correlation_id: correlation_id,
        chunks_cited: chunks.size,
        pages: pages,
        section_identities: section_identities,
        documents: chunks.filter_map { |chunk| chunk[:document_id].presence }.uniq
      }
    end.sort_by { |entry| entry[:correlation_id] }
  end

  def cost_summary(rows, pilot_events)
    routes = pilot_events.select { |event| event[:event] == "evidence_route" }
    return { status: "logs_not_available" } if routes.empty? || rows.empty?

    cost_by_query = routes.map do |route|
      # Legacy per-query figure: the generation/query row, not the semantic
      # row that shares correlation_id and not the full-turn sum. Totals
      # already include every source once.
      cost_row = rows.find { |row| query_row?(row) && row[:correlation_id] == route[:correlation_id] }
      cost = cost_row ? row_cost(cost_row) : 0
      {
        correlation_id: route[:correlation_id],
        user_id: integer_or_nil(route[:user_id]),
        cost_usd: cost.round(6)
      }
    end

    by_user = cost_by_query.group_by { |entry| entry[:user_id] }
    {
      status: "available",
      total_usd: cost_by_query.sum { |entry| entry[:cost_usd] }.round(6),
      avg_cost_per_query_usd: (cost_by_query.sum { |entry| entry[:cost_usd] }.to_f / cost_by_query.size).round(6),
      by_user: by_user.map do |user_id, entries|
        {
          user_id: user_id,
          queries: entries.size,
          total_cost_usd: entries.sum { |e| e[:cost_usd] }.round(6),
          avg_cost_per_query_usd: (entries.sum { |e| e[:cost_usd] }.to_f / entries.size).round(6)
        }
      end.sort_by { |entry| -entry[:total_cost_usd] }
    }
  end

  def repeat_usage(pilot_events)
    routes = pilot_events.select { |event| event[:event] == "evidence_route" }
    return { status: "logs_not_available" } if routes.empty?

    by_user_day = routes.group_by do |route|
      user_id = integer_or_nil(route[:user_id])
      ts = parse_time(route[:ts])
      day = ts ? ts.to_date : "unknown"
      [ user_id, day ]
    end

    queries_by_user_day = by_user_day.map do |(user_id, day), group|
      { user_id: user_id, date: day == "unknown" ? "unknown" : day.iso8601, count: group.size }
    end.first(50)
    users_by_days = by_user_day.keys.group_by { |k| k[0] }.transform_values { |keys| keys.map { |k| k[1] }.uniq }

    repeat_questions = routes.group_by do |route|
      [ integer_or_nil(route[:user_id]), route[:question_sha256].presence ]
    end.transform_values(&:size).select { |_key, count| count > 1 }

    top_repeated_questions = repeat_questions.sort_by { |_key, count| -count }.first(10).map do |(user_id, question_sha256), count|
      { user_id: user_id, question_sha256: question_sha256, count: count }
    end

    {
      status: "available",
      queries_by_user_day: queries_by_user_day,
      users_with_multiple_days: users_by_days.count { |_user_id, days| days.size >= 2 },
      repeat_questions_count: repeat_questions.size,
      top_repeated_questions: top_repeated_questions
    }
  end

  def cache_metrics(events)
    return {
      hits: nil, misses: nil, avoided: nil, hit_rate: nil,
      estimated_cost_avoided: nil, unique_digests: nil
    } unless @usage_logs_loaded

    hits = events.count { |event| event[:event] == "photo_cache_hit" }
    misses = events.count { |event| event[:event] == "photo_cache_miss" }
    denominator = hits + misses
    {
      hits: hits,
      misses: misses,
      avoided: events.count { |event| event[:event] == "visual_llm_call_avoided" },
      hit_rate: denominator.zero? ? 0.0 : (hits.to_f / denominator).round(4),
      estimated_cost_avoided: events
        .select { |event| event[:event] == "visual_llm_call_avoided" }
        .sum { |event| event[:estimated_cost_avoided].to_f }.round(6),
      unique_digests: events
        .select { |event| event[:event] == "photo_submitted" }
        .filter_map { |event| event[:image_digest_prefix].presence }.uniq.size
    }
  end

  def photo_error_rate(events)
    return nil unless @usage_logs_loaded

    submitted = events.count { |event| event[:event] == "photo_submitted" }
    return 0.0 if submitted.zero?

    (events.count { |event| event[:event] == "photo_failed" }.to_f / submitted).round(4)
  end

  def photo_insights(events)
    completed = events.select { |event| event[:event] == "photo_completed" }
    {
      components: completed.filter_map { |event| event[:canonical_name].presence }.tally,
      manufacturers: completed.filter_map { |event| event[:manufacturer].presence }.tally,
      visible_models: completed.filter_map { |event| event[:model_visible].presence }.tally,
      conditions: completed.filter_map { |event| event[:condition].presence }.tally,
      unknown_count: completed.count do |event|
        [ event[:canonical_name], event[:manufacturer], event[:model_visible], event[:condition] ].any? do |value|
          value.to_s.casecmp?("UNKNOWN")
        end
      end
    }
  end

  def source_references(records)
    Array(records).flat_map do |record|
      docs = Array(record[:doc_refs]).filter_map do |doc|
        value = doc.to_h.deep_symbolize_keys
        value[:canonical_name].presence
      end
      docs.presence || Array(record[:citation_titles]).compact_blank
    end.tally.sort_by { |name, count| [ -count, name ] }.first(20).to_h
  end

  def manual_batches
    scope = @account_id ? WebManualBatch.where(account_id: @account_id) : WebManualBatch.all
    scope.order(:id).pluck(:id, :account_id, :status, :chunks_count, :filename).map do |values|
      %i[id account_id status chunks_count filename].zip(values).to_h
    end
  end

  def query_row?(row)
    row[:source] == "query"
  end

  def visual_row?(row)
    query_row?(row) && row[:route] == "visual_query"
  end

  def row_cost(row)
    BedrockQuery.new(
      model_id: row[:model_id],
      input_tokens: row[:input_tokens],
      output_tokens: row[:output_tokens],
      cache_read_tokens: row[:cache_read_tokens],
      cache_creation_tokens: row[:cache_creation_tokens]
    ).cost
  end

  # H10: fixed at 1 in a single-day report; a multi-day @range must count
  # distinct calendar days with any activity instead.
  def active_days(user_rows, events, user_messages)
    (
      user_rows.filter_map { |row| row[:created_at]&.to_date } +
      events.filter_map { |event| parse_time(event[:ts])&.to_date } +
      user_messages.filter_map { |message| message[:ts]&.to_date }
    ).uniq.size
  end

  def percentile(sorted_values, pct)
    return nil if sorted_values.empty?

    sorted_values[((pct / 100.0) * (sorted_values.size - 1)).round]
  end

  def parse_time(value)
    Time.zone.parse(value.to_s) if value.present?
  rescue ArgumentError, TypeError
    nil
  end

  def integer_or_nil(value)
    Integer(value, exception: false)
  end
end
