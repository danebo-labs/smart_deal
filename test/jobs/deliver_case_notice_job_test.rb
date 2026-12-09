# frozen_string_literal: true

require "test_helper"
require_relative "../support/field_case_history_helper"

class DeliverCaseNoticeJobTest < ActiveSupport::TestCase
  include FieldCaseHistoryHelper

  setup { enable_history! }
  teardown { disable_history! }

  test "sends the opening text once to each number" do
    account = accounts(:legacy)
    account.update!(
      whatsapp_contacts: [ "+56911111111", "+56922222222" ],
      whatsapp_notices: { "case_opened" => { "enabled" => true, "body" => "Por {{tecnico}}. {{titulo}}. {{hora}}." } }
    )
    kase = open_case
    kase.update!(title: "Puerta", opened_at: Time.zone.local(2026, 12, 4, 13, 5))
    sent = []
    isolate_env("WHATSAPP_NOTICES_ENABLED", "1") do
      with_outbound(sent) do
        DeliverWhatsappNoticeJob.perform_now(field_case_id: kase.id, event: "case_opened")
        DeliverWhatsappNoticeJob.perform_now(field_case_id: kase.id, event: "case_opened")
      end
    end

    assert_equal "+56911111111", sent[0][:to]
    assert_equal "+56922222222", sent[1][:to]
    assert_equal "Por user1@example.com. Puerta. 04-12-2026 13:05.", sent[0][:body]
    assert_equal 2, WhatsappNoticeDelivery.where(field_case_id: kase.id, status: "sent").count
  end

  test "a later event sends its own text and does not repeat the opening" do
    account = accounts(:legacy)
    account.update!(
      whatsapp_contacts: [ "+56911111111" ],
      whatsapp_notices: {
        "case_opened" => { "enabled" => true, "body" => "abre" },
        "case_closed" => { "enabled" => true, "body" => "cierra {{titulo}}" }
      }
    )
    kase = open_case
    kase.update!(title: "Puerta")
    sent = []
    isolate_env("WHATSAPP_NOTICES_ENABLED", "1") do
      with_outbound(sent) do
        DeliverWhatsappNoticeJob.perform_now(field_case_id: kase.id, event: "case_closed")
      end
    end

    assert_equal "cierra Puerta", sent[0][:body]
    assert_equal 0, WhatsappNoticeDelivery.where(field_case_id: kase.id, event: "case_opened").count
  end

  test "a closed case uses the product text when the account only enabled opening" do
    account = accounts(:legacy)
    account.update!(
      whatsapp_contacts: [ "+56911111111" ],
      whatsapp_notices: { "case_opened" => { "enabled" => true, "body" => "abre" } }
    )
    kase = open_case
    kase.update!(title: "Puerta", last_activity_at: Time.zone.local(2026, 12, 4, 14, 41))
    sent = []
    isolate_env("WHATSAPP_NOTICES_ENABLED", "1") do
      with_outbound(sent) do
        DeliverWhatsappNoticeJob.perform_now(field_case_id: kase.id, event: "case_closed")
      end
    end

    assert_equal(
      "Danebo Vertical - Notificación\n\nCaso: Puerta\n\nTécnico: user1@example.com\nSe ha detectado que este caso atendido por el tecnico user1@example.com ha sido resuelto\n\nFecha/Hora: 04-12-2026 14:41.",
      sent[0][:body]
    )
  end

  test "a closed case stays quiet when opening notices are off" do
    account = accounts(:legacy)
    account.update!(
      whatsapp_contacts: [ "+56911111111" ],
      whatsapp_notices: { "case_opened" => { "enabled" => false, "body" => "abre" } }
    )
    kase = open_case
    sent = []
    isolate_env("WHATSAPP_NOTICES_ENABLED", "1") do
      with_outbound(sent) do
        DeliverWhatsappNoticeJob.perform_now(field_case_id: kase.id, event: "case_closed")
      end
    end

    assert_empty sent
  end

  test "uses the approved template variables when a content sid is stored" do
    account = accounts(:legacy)
    account.update!(
      whatsapp_contacts: [ "+56911111111" ],
      whatsapp_notices: { "case_opened" => { "enabled" => true, "body" => "", "content_sid" => "HXopen" } }
    )
    kase = open_case
    kase.update!(title: "Puerta")
    sent = []
    isolate_env("WHATSAPP_NOTICES_ENABLED", "1") do
      with_outbound(sent) do
        DeliverWhatsappNoticeJob.perform_now(field_case_id: kase.id, event: "case_opened")
      end
    end

    assert_equal "HXopen", sent.first[:content_sid]
    assert_equal "user1@example.com", sent.first[:variables]["1"]
    assert_equal "Puerta", sent.first[:variables]["2"]
  end

  test "does nothing when the switch is off" do
    account = accounts(:legacy)
    account.update!(
      whatsapp_contacts: [ "+56911111111" ],
      whatsapp_notices: { "case_opened" => { "enabled" => true, "body" => "abre" } }
    )
    kase = open_case
    sent = []
    isolate_env("WHATSAPP_NOTICES_ENABLED", nil) do
      with_outbound(sent) do
        DeliverWhatsappNoticeJob.perform_now(field_case_id: kase.id, event: "case_opened")
      end
    end

    assert_empty sent
  end

  private

  def with_outbound(sent)
    original = Whatsapp::Outbound.method(:deliver)
    Whatsapp::Outbound.define_singleton_method(:deliver) do |to:, body:, content_sid: nil, variables: nil|
      sent << { to: to, body: body, content_sid: content_sid, variables: variables }
    end
    yield
  ensure
    Whatsapp::Outbound.define_singleton_method(:deliver, original)
  end
end
