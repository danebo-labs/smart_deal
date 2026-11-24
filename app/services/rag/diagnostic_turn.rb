# frozen_string_literal: true

module Rag
  # The interpreter's turn-local proposal. It can focus an existing Retrieve
  # and guide composition. It cannot authorize a source, a procedure or a write.
  class DiagnosticTurn
    STATES = %w[undetermined persists cleared_in_test].freeze
    MAX_OBJECTIVE = 120

    def self.schema
      {
        type: "object", additionalProperties: false, required: %w[status],
        properties: {
          status: { type: "string", enum: STATES },
          symptom: { type: "string", maxLength: ActiveEpisode::MAX_OBSERVATION_CHARS },
          test: { type: "string", maxLength: ActiveEpisode::MAX_OBSERVATION_CHARS },
          objective: { type: "string", maxLength: MAX_OBJECTIVE },
          search: { type: "string", maxLength: MAX_OBJECTIVE }
        }
      }
    end

    def self.parse(raw, turn:)
      return unless raw.is_a?(Hash) && (raw.keys - schema[:properties].keys.map(&:to_s)).empty?
      return unless STATES.include?(raw["status"])

      symptom = literal(raw["symptom"], turn)
      test = literal(raw["test"], turn)
      return if raw["status"] != "undetermined" && symptom.nil?
      return if raw["status"] == "cleared_in_test" && (test.nil? || test == symptom)

      new(raw["status"], symptom, test, bounded(raw["objective"]), bounded(raw["search"]))
    end

    def self.literal(text, turn)
      return unless text.is_a?(String) && text.present? && text.length <= ActiveEpisode::MAX_OBSERVATION_CHARS

      span = TurnPerception.locate(text, turn)
      turn[span["start"]...span["end"]] if span["status"] == "located"
    end

    def self.bounded(text)
      return unless text.is_a?(String) && text.length <= MAX_OBJECTIVE

      text.squish.presence
    end
    private_class_method :literal, :bounded

    attr_reader :status, :symptom, :test, :objective, :search

    def initialize(status, symptom, test, objective, search, indexed: false)
      @status = status
      @symptom = symptom
      @test = test
      @objective = objective
      @search = search if objective || indexed
      @indexed = indexed
    end

    def without_symptom_evidence?
      @indexed && status == "undetermined"
    end

    def closes?(episode)
      status == "cleared_in_test" && objective.nil? && AnswerContract.unresolved_diagnostic_checks(episode).empty?
    end

    def to_trace
      { "status" => status, "symptom" => symptom, "test" => test, "objective" => objective, "search" => search }.compact
    end

    def focus_query(text)
      return text unless search

      focused = [ text, search ].join("\n")
      focused.length <= FollowupQueryRewriter::MAX_COMPOSED_CHARS ? focused : text
    end

    def prompt(episode)
      if closes?(episode)
        return "El resultado del diagnóstico se limita a esta prueba reportada por el técnico. Conserva por separado lo que hizo, lo que funcionó y qué pasó con el síntoma. Cierra el intercambio sin otra pregunta. Conserva las condiciones y advertencias de seguridad aplicables."
      end

      lines = [ "Estado del síntoma original según la interpretación de este turno: #{status}." ]
      lines << "Resultado declarado: «#{symptom}»." if symptom
      lines << "Prueba declarada: «#{test}»." if test
      lines << "Objetivo de diagnóstico propuesto: #{objective}. Contrástalo con las fuentes entregadas. Cuando la fuente solo explica la función de una señal, pide una observación del componente en lugar de indicar una medición." if objective
      AnswerContract.unresolved_diagnostic_checks(episode).first(4).each do |row|
        lines << "Comprobación pendiente #{row['question_id']}.#{row['part_id']}#{" (#{row['purpose']})" if row['purpose']}: #{row['text']}"
      end
      lines << "Si sigue pendiente una comprobación indispensable, pregunta por su dato faltante. Conserva las verificaciones de seguridad y usa el identificador de la parte si la retomas."
      lines.join("\n")
    end
  end
end
