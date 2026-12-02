# frozen_string_literal: true

# Speech usage is separate from Bedrock tokens and costs. A missing token
# count means the speech provider did not report it for that transcription.
class VoiceUsageReport
  TOKEN_COUNT = "COALESCE((payload->>'total_tokens')::bigint, (payload->>'input_tokens')::bigint + (payload->>'output_tokens')::bigint)"

  def self.scope(range:, account_id:, user_ids: [])
    relation = PilotEvent.occurred_within(range).where(event: FieldCases::DictationAudio::EVENT)
    relation = relation.where(account_id:) if account_id
    relation = relation.where(user_id: user_ids) if user_ids.any?
    relation
  end

  def self.call(range:, account_id: nil, user_ids: [])
    rows = scope(range:, account_id:, user_ids:).group(:account_id, :user_id).pluck(:account_id, :user_id, Arel.sql(<<~SQL.squish))
      COUNT(*), SUM((payload->>'duration_seconds')::numeric), SUM((payload->>'billed_seconds')::numeric),
      SUM((payload->>'cost')::numeric), SUM(#{TOKEN_COUNT}), COUNT(#{TOKEN_COUNT})
    SQL
    {
      total: summarize(rows),
      per_account: rows.group_by(&:first).map { |id, records| summarize(records).merge(account_id: id) },
      per_user: rows.map { |row| summarize([ row ]).merge(account_id: row[0], user_id: row[1]) }
    }
  end

  def self.summarize(rows)
    reports = rows.sum { |row| row[7].to_i }
    {
      transcriptions: rows.sum { |row| row[2].to_i }, duration_seconds: rows.sum { |row| row[3].to_f }.round(3),
      billed_seconds: rows.sum { |row| row[4].to_f }.round(3),
      estimated_cost_usd: rows.sum { |row| row[5].to_f }.round(6),
      total_tokens: (rows.sum { |row| row[6].to_i } if reports.positive?), token_reports: reports
    }
  end
  private_class_method :summarize
end
