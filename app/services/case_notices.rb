# frozen_string_literal: true

# Outbound case notices. Off unless WHATSAPP_NOTICES_ENABLED=1.
# This does not mount the WhatsApp chat webhook.
module CaseNotices
  def self.enabled?
    ENV["WHATSAPP_NOTICES_ENABLED"] == "1"
  end
end
