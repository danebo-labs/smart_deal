# frozen_string_literal: true

require "test_helper"
require_relative "../support/field_case_history_helper"
require_relative "../support/field_dictation_stt_helper"

class FieldCaseTranscriptionsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include FieldCaseHistoryHelper
  include FieldDictationSttHelper

  setup { sign_in users(:one) }

  test "returns the editable transcript or empty text without creating a case or turn" do
    kase = open_case
    [ [ "  Medí 12 V.  ", kase.id ], [ "  ", nil ] ].each do |text, field_case_id|
      stt = Object.new
      stt.define_singleton_method(:transcribe_audio) { |**| Struct.new(:text).new(text) }
      with_field_stt(stt) do
        assert_no_difference([ "FieldCase.count", "FieldTurn.count", "VoiceDictation.count" ]) do
          transcribe(field_case_id:)
        end
        assert_response :success
        assert_equal "private, no-store", response.headers["Cache-Control"]
        assert_equal({ "text" => text.presence || "" }, response.parsed_body)
      end
    end
  end

  test "applies history, ownership and upload validation before calling STT" do
    other_case = open_case(user: colleague)
    with_field_stt(Object.new) do
      transcribe(field_case_id: other_case.id)
      assert_response :not_found
      transcribe(duration_ms: "45001")
      assert_response :unprocessable_entity
      assert_equal "duration", response.parsed_body["error"]
      transcribe(audio: "audio")
      assert_response :unprocessable_entity
      assert_equal "audio", response.parsed_body["error"]
      with_shared_session(true) do
        transcribe
        assert_response :not_found
      end
    end
  end

  test "returns a recoverable provider error and a distinct unavailable response" do
    stt = Object.new
    [ SpeechToText::ProviderError, Net::WriteTimeout ].each do |error|
      stt.define_singleton_method(:transcribe_audio) { |**| raise error }
      with_field_stt(stt) do
        transcribe(duration_ms: "45000")
        assert_response :bad_gateway
        assert_equal "stt_failed", response.parsed_body["error"]
      end
    end

    with_field_stt(nil) do
      transcribe
      assert_response :service_unavailable
      assert_equal "stt_unavailable", response.parsed_body["error"]
    end
  end

  private

  def transcribe(**overrides)
    file = Rack::Test::UploadedFile.new(StringIO.new("fake clip"), "audio/webm", true, original_filename: "dictado.webm")
    post transcribe_field_cases_path, params: { audio: file, duration_ms: "1000" }.merge(overrides), headers: { "Accept" => "application/json" }
  ensure
    file.close
  end
end
