# frozen_string_literal: true

require "test_helper"

class CaseNoticesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup { sign_in users(:one), scope: :user }

  test "shows the opening form" do
    get case_notice_path

    assert_response :success
    assert_match "Danebo Vertical - Notificación", response.body
    assert_match "Caso: {{titulo}}", response.body
  end

  test "saves numbers and the opening text without dropping other events" do
    accounts(:legacy).update!(whatsapp_notices: {
      "case_closed" => { "enabled" => false, "body" => "cierre" },
      "case_opened" => { "enabled" => true, "body" => "abre", "content_sid" => "HXopen" }
    })

    patch case_notice_path, params: {
      case_notice: { enabled: "1", body: "Caso {{titulo}}", contacts: "+56911111111\n+56922222222" }
    }

    assert_redirected_to case_notice_path
    account = accounts(:legacy).reload
    assert_equal [ "+56911111111", "+56922222222" ], account.whatsapp_contacts
    assert_equal "Caso {{titulo}}", account.whatsapp_notices.dig("case_opened", "body")
    assert_equal true, account.whatsapp_notices.dig("case_opened", "enabled")
    assert_equal "HXopen", account.whatsapp_notices.dig("case_opened", "content_sid")
    assert_equal "cierre", account.whatsapp_notices.dig("case_closed", "body")
  end

  test "rejects a number without a country code" do
    patch case_notice_path, params: {
      case_notice: { enabled: "1", body: "Hola", contacts: "56911111111" }
    }

    assert_response :unprocessable_entity
    assert_empty accounts(:legacy).reload.whatsapp_contacts
  end
end
