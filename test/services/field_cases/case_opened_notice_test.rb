# frozen_string_literal: true

require "test_helper"
require_relative "../../support/field_case_history_helper"

class FieldCases::CaseOpenedNoticeTest < ActiveSupport::TestCase
  include FieldCaseHistoryHelper
  include ActiveJob::TestHelper

  setup { enable_history! }
  teardown { disable_history! }

  test "publishing the first turn asks for the opening event" do
    kase = open_case
    turn = admit(kase, message: "la puerta no cierra").turn
    calls = []
    with_enqueue_recorder(calls) do
      result = close_turn(kase, turn, technical_state: { "goal" => { "text" => "Puerta" } })
      assert result.ok?, result.error.inspect
    end

    assert_equal [ [ kase.id, "case_opened" ] ], calls
    assert_equal "Puerta", kase.reload.title
  end

  test "a failed first turn does not ask for a notice" do
    kase = open_case
    turn = admit(kase).turn
    calls = []
    with_enqueue_recorder(calls) do
      result = close_turn(kase, turn, outcome: "failed", response: nil, technical_state: nil, failure_code: "vision")
      assert result.ok?, result.error.inspect
    end

    assert_empty calls
  end

  test "the second published turn does not ask for the opening event" do
    kase = open_case
    first = admit(kase, message: "uno", client_submission_id: "sub-one").turn
    calls = []
    with_enqueue_recorder(calls) do
      assert close_turn(kase, first).ok?
      second = admit(kase, message: "dos", client_submission_id: "sub-two").turn
      assert close_turn(kase, second).ok?
    end

    assert_equal [ [ kase.id, "case_opened" ] ], calls
  end

  test "a published turn that closed the diagnosis asks for the closing event" do
    kase = open_case
    first = admit(kase, message: "uno", client_submission_id: "sub-one").turn
    calls = []
    with_enqueue_recorder(calls) do
      assert close_turn(kase, first).ok?
      second = admit(kase, message: "dos", client_submission_id: "sub-two").turn
      assert close_turn(kase, second, case_closed: true).ok?
    end

    assert_equal [ [ kase.id, "case_opened" ], [ kase.id, "case_closed" ] ], calls
  end

  test "fills technician title and time and leaves unknown markers" do
    kase = open_case
    kase.update!(title: "Puerta", opened_at: Time.zone.local(2026, 12, 4, 13, 5))
    text = FieldCases::WhatsappNotice.render(kase, FieldCases::WhatsappNotice::OPENING_BODY)

    assert_equal "Danebo Vertical - Notificación\n\nCaso: Puerta\n\nHora: 04-12-2026 13:05.", text
    assert_equal "Hola {{otro}}", FieldCases::WhatsappNotice.render(kase, "Hola {{otro}}")
  end

  test "the closing text names the technician and uses the resolution time" do
    kase = open_case
    kase.update!(title: "Puerta", last_activity_at: Time.zone.local(2026, 12, 4, 14, 41))
    text = FieldCases::WhatsappNotice.render(
      kase, FieldCases::WhatsappNotice::CLOSING_BODY, event: "case_closed"
    )

    assert_equal(
      "Danebo Vertical - Notificación\n\nCaso: Puerta\n\nTécnico: user1@example.com\nSe ha detectado que este caso atendido por el tecnico user1@example.com ha sido resuelto\n\nFecha/Hora: 04-12-2026 14:41.",
      text
    )
  end

  test "uses the first turn text when the title is still blank" do
    kase = open_case
    kase.update!(title: nil)
    admit(kase, message: "la puerta no cierra")

    assert_equal "la puerta no cierra", FieldCases::WhatsappNotice.title_for(kase)
  end

  test "schedules only the requested event after the transaction closes" do
    account = accounts(:legacy)
    account.update!(
      whatsapp_contacts: [ "+56911111111" ],
      whatsapp_notices: {
        "case_opened" => { "enabled" => true, "body" => "abre" },
        "case_closed" => { "enabled" => true, "body" => "cierra" }
      }
    )
    kase = open_case(account:)
    isolate_env("WHATSAPP_NOTICES_ENABLED", "1") do
      with_immediate_commit do
        assert_enqueued_jobs 1, only: DeliverWhatsappNoticeJob do
          FieldCases::WhatsappNotice.enqueue(field_case: kase, event: "case_closed")
        end
      end
    end

    event = enqueued_jobs.last[:args].last
    assert_equal "case_closed", event["event"] || event[:event]
  end

  test "does not schedule when the switch is off or the notice is disabled" do
    account = accounts(:legacy)
    account.update!(
      whatsapp_contacts: [ "+56911111111" ],
      whatsapp_notices: { "case_opened" => { "enabled" => false, "body" => "abre" } }
    )
    kase = open_case(account:)
    isolate_env("WHATSAPP_NOTICES_ENABLED", nil) do
      assert_no_enqueued_jobs only: DeliverWhatsappNoticeJob do
        FieldCases::WhatsappNotice.enqueue(field_case: kase, event: "case_opened")
      end
    end
    isolate_env("WHATSAPP_NOTICES_ENABLED", "1") do
      assert_no_enqueued_jobs only: DeliverWhatsappNoticeJob do
        FieldCases::WhatsappNotice.enqueue(field_case: kase, event: "case_opened")
      end
    end
  end

  private

  def with_enqueue_recorder(calls)
    original = FieldCases::WhatsappNotice.method(:enqueue)
    FieldCases::WhatsappNotice.define_singleton_method(:enqueue) do |field_case:, event:|
      calls << [ field_case.id, event ]
    end
    yield
  ensure
    FieldCases::WhatsappNotice.define_singleton_method(:enqueue, original)
  end

  def with_immediate_commit
    original = ActiveRecord.method(:after_all_transactions_commit)
    ActiveRecord.define_singleton_method(:after_all_transactions_commit) { |&block| block.call }
    yield
  ensure
    ActiveRecord.define_singleton_method(:after_all_transactions_commit, original)
  end
end
