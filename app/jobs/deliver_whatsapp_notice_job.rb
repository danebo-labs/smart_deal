# frozen_string_literal: true

# Delivers one account template to that account's WhatsApp numbers.
# One job per case and event. A sent row is not sent again.
class DeliverWhatsappNoticeJob < ApplicationJob
  queue_as :default

  def perform(field_case_id:, event:)
    return unless CaseNotices.enabled?

    kase = FieldCase.find_by(id: field_case_id)
    return unless kase

    account = kase.account
    notice = FieldCases::WhatsappNotice.template(account, event)
    return unless FieldCases::WhatsappNotice.deliverable?(account, event)

    body = FieldCases::WhatsappNotice.render(kase, notice["body"].to_s, event: event)
    content_sid = notice["content_sid"].presence
    variables = content_sid ? FieldCases::WhatsappNotice.variables_for(kase, event: event) : nil
    account.whatsapp_contacts.each do |phone|
      deliver_one(kase, event, phone, body, content_sid, variables)
    end
  end

  private

  def deliver_one(kase, event, phone, body, content_sid, variables)
    delivery = WhatsappNoticeDelivery.create_or_find_by!(field_case_id: kase.id, event: event, recipient: phone) do |row|
      row.account = kase.account
      row.status = "pending"
    end
    delivery.with_lock do
      unless delivery.status == "sent"
        Whatsapp::Outbound.deliver(to: phone, body: body, content_sid: content_sid, variables: variables)
        delivery.update!(status: "sent", error: nil)
      end
    end
  rescue StandardError => error
    delivery&.update(status: "failed", error: error.message.to_s.truncate(300)) if delivery&.persisted? && delivery.status != "sent"
    raise
  end
end
