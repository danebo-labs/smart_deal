# frozen_string_literal: true

module FieldCases
  # Only opted-in accounts retain the original microphone clip for auditing.
  class DictationAudio
    PREFIX = "field_dictation_audits"
    RETENTION = 7.days
    EVENT = "voice_transcription"
    ID = /\Adictation:[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/

    def self.enabled?(account)
      allowed = ENV.fetch("FIELD_DICTATION_AUDIO_CAPTURE_ACCOUNT_IDS", "").split(",").map(&:strip)
      account && allowed.include?(account.id.to_s)
    end

    def self.capture(account:, user:, id:, bytes:, content_type:, extension:)
      return { audio_status: "uncaptured" } unless enabled?(account)

      expires_at = Time.current + RETENTION
      prefix = "#{PREFIX}/#{account.id}/#{user.id}/#{id.delete_prefix('dictation:')}/"
      key = "#{prefix}audio.#{extension}"
      store = S3DocumentsService.new
      return { audio_status: "capture_failed" } if store.bucket_name.blank?

      job = FieldDictationAudioRetentionJob.set(wait_until: expires_at).perform_later(store.bucket_name, key)
      return { audio_status: "capture_failed" } unless job

      return { audio_status: "capture_failed" } unless store.upload_binary(key, bytes, content_type)

      { audio_status: "captured", audio_object_key: key, audio_bucket: store.bucket_name, audio_sha256: Digest::SHA256.hexdigest(bytes),
        audio_content_type: content_type, audio_expires_at: expires_at.iso8601 }
    rescue StandardError => e
      Rails.logger.warn("Field dictation audio capture failed: #{e.class}")
      { audio_status: "capture_failed" }
    end
  end
end
