# frozen_string_literal: true

module Whatsapp
  # Sends one WhatsApp message through Twilio. No retrieval and no model call.
  # A stored content_sid uses an approved template. Otherwise the body is free text.
  class Outbound
    class NotConfigured < StandardError; end

    def self.deliver(to:, body:, content_sid: nil, variables: nil)
      from = from_address
      raise NotConfigured, "TWILIO_WHATSAPP_FROM is blank" if from.blank?

      sid = ENV["TWILIO_ACCOUNT_SID"].presence
      token = ENV["TWILIO_AUTH_TOKEN"].presence
      raise NotConfigured, "Twilio credentials are blank" if sid.blank? || token.blank?

      payload = { from: from, to: "whatsapp:#{to}" }
      if content_sid.present?
        payload[:content_sid] = content_sid
        payload[:content_variables] = (variables || {}).to_json
      else
        payload[:body] = body
      end
      ::Twilio::REST::Client.new(sid, token).messages.create(**payload)
    end

    def self.from_address
      raw = ENV["TWILIO_WHATSAPP_FROM"].to_s.strip
      return if raw.blank?

      raw.start_with?("whatsapp:") ? raw : "whatsapp:#{raw}"
    end
  end
end
