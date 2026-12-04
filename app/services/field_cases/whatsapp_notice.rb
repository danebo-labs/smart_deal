# frozen_string_literal: true

module FieldCases
  # Schedules the template an account stored for an event.
  # The sentence lives on the account. Callers only pass the case and the event name.
  class WhatsappNotice
    OPENING_EVENT = "case_opened"
    OPENING_BODY = "Nuevo caso atendido por {{tecnico}}. Título: {{titulo}}. Hora: {{hora}}."
    TITLE_FALLBACK_MAX = 120

    def self.enqueue(field_case:, event:)
      event_name = event.to_s
      return unless CaseNotices.enabled?
      return unless deliverable?(field_case.account, event_name)

      case_id = field_case.id
      ActiveRecord.after_all_transactions_commit do
        DeliverWhatsappNoticeJob.perform_later(field_case_id: case_id, event: event_name)
      end
    rescue StandardError => error
      Rails.logger.error("Case notice enqueue failed: #{error.class}")
    end

    def self.deliverable?(account, event_name)
      notice = template(account, event_name)
      return false unless notice["enabled"] == true
      return false if account.whatsapp_contacts.blank?
      return false if notice["body"].to_s.strip.empty? && notice["content_sid"].blank?

      true
    end

    def self.template(account, event_name)
      entry = account.whatsapp_notices[event_name]
      entry.is_a?(Hash) ? entry : {}
    end

    def self.render(field_case, body)
      values = placeholders(field_case)
      body.to_s.gsub(/\{\{(tecnico|titulo|hora)\}\}/) { values[Regexp.last_match(1)] }
    end

    def self.variables_for(field_case)
      values = placeholders(field_case)
      { "1" => values["tecnico"], "2" => values["titulo"], "3" => values["hora"] }
    end

    def self.placeholders(field_case)
      {
        "tecnico" => field_case.user&.email.to_s,
        "titulo" => title_for(field_case),
        "hora" => hour_for(field_case)
      }
    end

    def self.title_for(field_case)
      title = field_case.title.to_s.strip
      return title if title.present?

      message = field_case.field_turns.find_by(sequence: 1)&.message.to_s.strip
      message.truncate(TITLE_FALLBACK_MAX)
    end

    def self.hour_for(field_case)
      time = field_case.opened_at&.in_time_zone
      return "" unless time

      time.strftime("%d-%m-%Y %H:%M")
    end
  end
end
