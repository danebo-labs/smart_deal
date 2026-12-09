# frozen_string_literal: true

module FieldCases
  # Schedules the notice for an event. Callers pass the case and the event name.
  # A stored body replaces the product text. A missing closing entry follows
  # the opening switch and the product closing text.
  class WhatsappNotice
    OPENING_EVENT = "case_opened"
    CLOSING_EVENT = "case_closed"
    OPENING_BODY = <<~TEXT.strip
      Danebo Vertical - Notificación

      Caso: {{titulo}}

      Hora: {{hora}}.
    TEXT
    CLOSING_BODY = <<~TEXT.strip
      Danebo Vertical - Notificación

      Caso: {{titulo}}

      Técnico: {{tecnico}}
      Se ha detectado que este caso atendido por el tecnico {{tecnico}} ha sido resuelto

      Fecha/Hora: {{hora}}.
    TEXT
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
      stored = account.whatsapp_notices[event_name]
      entry = stored.is_a?(Hash) ? stored.dup : {}
      if entry["body"].to_s.strip.empty? && entry["content_sid"].blank?
        entry["body"] = default_body(event_name)
      end
      if event_name == CLOSING_EVENT && !entry.key?("enabled")
        opening = account.whatsapp_notices[OPENING_EVENT]
        entry["enabled"] = opening.is_a?(Hash) && opening["enabled"] == true
      end
      entry
    end

    def self.default_body(event_name)
      event_name == CLOSING_EVENT ? CLOSING_BODY : OPENING_BODY
    end

    def self.render(field_case, body, event: OPENING_EVENT)
      values = placeholders(field_case, event:)
      body.to_s.gsub(/\{\{(tecnico|titulo|hora)\}\}/) { values[Regexp.last_match(1)] }
    end

    def self.variables_for(field_case, event: OPENING_EVENT)
      values = placeholders(field_case, event:)
      { "1" => values["tecnico"], "2" => values["titulo"], "3" => values["hora"] }
    end

    def self.placeholders(field_case, event: OPENING_EVENT)
      {
        "tecnico" => field_case.user&.email.to_s,
        "titulo" => title_for(field_case),
        "hora" => hour_for(field_case, event)
      }
    end

    def self.title_for(field_case)
      title = field_case.title.to_s.strip
      return title if title.present?

      message = field_case.field_turns.find_by(sequence: 1)&.message.to_s.strip
      message.truncate(TITLE_FALLBACK_MAX)
    end

    def self.hour_for(field_case, event = OPENING_EVENT)
      stamp = event.to_s == CLOSING_EVENT ? field_case.last_activity_at : field_case.opened_at
      time = stamp&.in_time_zone
      return "" unless time

      time.strftime("%d-%m-%Y %H:%M")
    end
  end
end
