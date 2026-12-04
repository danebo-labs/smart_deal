# frozen_string_literal: true

# One outbound notice for a case, an event and a phone number.
# A later retry of the same triple does not send again after status "sent".
class WhatsappNoticeDelivery < ApplicationRecord
  STATUSES = %w[pending sent failed].freeze

  belongs_to :account
  belongs_to :field_case

  validates :event, :recipient, :status, presence: true
  validates :status, inclusion: { in: STATUSES }
end
