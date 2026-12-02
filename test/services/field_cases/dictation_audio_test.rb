# frozen_string_literal: true

require "test_helper"

class FieldCases::DictationAudioTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "retains clips only for opted-in accounts and schedules deletion" do
    user = users(:one)
    id = "dictation:#{SecureRandom.uuid}"
    bytes = "the original microphone recording"
    args = { account: user.account, user:, id:, bytes:, content_type: "audio/webm", extension: "webm" }
    key = "field_dictation_audits/#{user.account_id}/#{user.id}/#{id.delete_prefix('dictation:')}/audio.webm"
    isolate_env("FIELD_DICTATION_AUDIO_CAPTURE_ACCOUNT_IDS", nil) do
      assert_no_enqueued_jobs do
        assert_equal({ audio_status: "uncaptured" }, FieldCases::DictationAudio.capture(**args))
      end
    end

    store = Object.new
    uploads = []
    store.define_singleton_method(:bucket_name) { "private-audit-bucket" }
    store.define_singleton_method(:upload_binary) { |*parts| uploads << parts; parts.first }
    original = S3DocumentsService.method(:new)
    S3DocumentsService.define_singleton_method(:new) { |**| store }
    isolate_env("FIELD_DICTATION_AUDIO_CAPTURE_ACCOUNT_IDS", user.account_id.to_s) do
      freeze_time do
        assert_enqueued_with(job: FieldDictationAudioRetentionJob, args: [ "private-audit-bucket", key ], at: 7.days.from_now) do
          captured = FieldCases::DictationAudio.capture(**args)
          assert_equal [ "captured", key, Digest::SHA256.hexdigest(bytes) ], captured.values_at(:audio_status, :audio_object_key, :audio_sha256)
        end
      end
    end
    assert_equal [ [ key, bytes, "audio/webm" ] ], uploads
  ensure
    S3DocumentsService.define_singleton_method(:new, original) if original
  end
end
