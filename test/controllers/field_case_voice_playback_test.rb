# frozen_string_literal: true

require "test_helper"
require_relative "../support/field_case_history_helper"

class FieldCaseVoicePlaybackTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include FieldCaseHistoryHelper

  setup { sign_in users(:one) }

  test "records browser events for the owner's spoken turn using server attribution" do
    kase = open_case
    turn = speakable_turn(kase)
    id = SecureRandom.uuid
    assert_difference("PilotEvent.where(event: 'voice_playback').count", 2) do
      %w[started ended].each do |status|
        post voice_playback_field_case_path(kase, turn_id: turn.id),
          params: { playback_id: id, trigger: "manual", status:, account_id: accounts(:climb).id, spoken: "Untrusted" }, as: :json
        assert_response :no_content
      end
    end
    events = PilotEvent.where(event: "voice_playback", correlation_id: turn.correlation_id).order(:id)
    assert_equal %w[started ended], events.map { |event| event.payload["playback_status"] }
    assert events.all? { |event| event.account_id == kase.account_id && event.user_id == kase.user_id }
    assert_equal [ Digest::SHA256.hexdigest("Resultado hablado.") ], events.map { |event| event.payload["spoken_sha256"] }.uniq
    assert_not events.first.payload.key?("spoken")
  end

  test "rejects events for another user's case or unsupported statuses" do
    foreign = open_case(user: colleague)
    own = open_case
    invalid = { playback_id: SecureRandom.uuid, trigger: "automatic", status: "unavailable" }
    assert_no_difference("PilotEvent.count") do
      post voice_playback_field_case_path(foreign, turn_id: speakable_turn(foreign).id), params: invalid, as: :json
      assert_response :not_found
      post voice_playback_field_case_path(own, turn_id: speakable_turn(own).id), params: invalid.merge(status: "heard"), as: :json
      assert_response :unprocessable_entity
    end
  end

  private

  def speakable_turn(kase)
    turn = admit(kase).turn
    close_turn(kase, turn, response: { "published_text" => "Resultado publicado.", "spoken" => "Resultado hablado.", "citations" => [] }).turn
  end
end
