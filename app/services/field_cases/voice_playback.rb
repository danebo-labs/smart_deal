# frozen_string_literal: true

module FieldCases
  class VoicePlayback
    EVENT = "voice_playback"
    TRIGGERS = %w[manual automatic].freeze
    STATUSES = %w[started ended interrupted unavailable error].freeze
    ID = /\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/

    def self.record(turn, id:, trigger:, status:)
      spoken = turn.response&.dig("spoken")
      return false unless turn.status == "completed" && spoken.present?
      return false unless id.is_a?(String) && id.match?(ID) && TRIGGERS.include?(trigger) && STATUSES.include?(status)

      kase = turn.field_case
      PilotUsageLog.log(EVENT, account_id: kase.account_id, user_id: kase.user_id,
        field_case_id: kase.id, field_turn_id: turn.id, correlation_id: turn.correlation_id,
        playback_id: id, playback_trigger: trigger, playback_status: status, spoken_sha256: Digest::SHA256.hexdigest(spoken))
    end
  end
end
