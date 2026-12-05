# frozen_string_literal: true

module FieldCases
  # Builds the administrator report from a case the technician already published.
  # It copies recorded facts, consultations and analyses. It does not call a model
  # and it does not fill a price, a building name or a measurement the case lacks.
  class TechnicalReport
    FACT_LABELS = {
      "manufacturer" => "Fabricante",
      "model" => "Modelo",
      "controller" => "Controlador",
      "fault_code" => "Código de falla"
    }.freeze
    MONTHS = %w[enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre].freeze

    def self.call(account:, user:, field_case_id:)
      new(account:, user:, field_case_id:).call
    end

    def initialize(account:, user:, field_case_id:)
      @account = account
      @user = user
      @field_case_id = field_case_id
    end

    def call
      refusal = Guard.gate(account: @account, user: @user)
      return refusal if refusal

      kase = owned_case
      return Result.new(:not_found) unless kase

      turns = kase.field_turns.includes(:field_photo).order(:sequence).to_a
      document = compose(kase, turns)
      Result.new(:ok, field_case: kase, payload: {
        "bytes" => TechnicalReportPdf.render(document),
        "filename" => "informe-caso-#{kase.id}.pdf"
      })
    end

    private

    def owned_case
      number = Integer(@field_case_id, exception: false)
      return nil unless number&.positive?

      FieldCase.find_by(id: number, account_id: @account.id, user_id: @user.id)
    end

    def compose(kase, turns)
      state = kase.technical_state.is_a?(Hash) ? kase.technical_state : {}
      moment = (kase.last_activity_at || kase.opened_at).in_time_zone
      {
        reference: "CASO-#{kase.id}",
        date: "#{moment.day} de #{MONTHS[moment.month - 1]} de #{moment.year}",
        technician: @user.email.to_s,
        account: @account.display_name.to_s,
        host: AccountHosts.canonical_host(@account.slug),
        subject: subject_for(kase, state, turns),
        equipment: equipment_for(state),
        references: references_for(state),
        turns: turns.filter_map { |turn| turn_for(turn) }
      }
    end

    def subject_for(kase, state, turns)
      title = kase.title.to_s.strip
      return title if title.present?

      goal = state.dig("goal", "text").to_s.strip
      return goal if goal.present?

      turns.find { |turn| turn.message.to_s.strip.present? }&.message.to_s.strip.presence || "Caso #{kase.id}"
    end

    def equipment_for(state)
      facts = state["facts"]
      return [] unless facts.is_a?(Hash)

      FACT_LABELS.filter_map do |key, label|
        entry = facts[key]
        next unless entry.is_a?(Hash) && entry["status"] == "known"

        value = entry["value"].to_s.strip
        next if value.empty?

        "#{label}: #{value}"
      end
    end

    def references_for(state)
      Array(state["identifiers"]).filter_map do |row|
        next unless row.is_a?(Hash)

        row["value"].to_s.strip.presence
      end.uniq
    end

    def turn_for(turn)
      return nil unless turn.status == "completed"

      analysis = clean(turn.response.is_a?(Hash) ? turn.response["published_text"] : nil)
      return nil if analysis.empty?

      {
        sequence: turn.sequence,
        consultation: clean(turn.message).presence || "Consulta sin texto.",
        analysis: analysis,
        photo: photo_for(turn)
      }
    end

    def photo_for(turn)
      photo = turn.field_photo
      return nil unless photo
      return nil if photo.thumbnail_data.blank?

      type = photo.thumbnail_content_type.to_s
      return nil unless %w[image/jpeg image/jpg image/png].include?(type)

      { bytes: photo.thumbnail_data, type: type }
    end

    def clean(text)
      text.to_s.gsub("**", "").gsub(/\r\n?/, "\n").strip.presence
    end
  end
end
