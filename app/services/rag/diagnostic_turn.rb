# frozen_string_literal: true

module Rag
  # The interpreter's turn-local proposal. It can focus an existing Retrieve
  # and guide composition. It cannot authorize a source, a procedure or a write.
  class DiagnosticTurn
    STATES = %w[undetermined persists cleared_in_test].freeze
    MAX_OBJECTIVE = 120

    GUIDANCE = <<~TEXT.freeze
      You are the case diagnostician. Return one diagnostic proposal with the perception. Work against the original symptom, the latest published question and the technician's accumulated findings.
      First decide what the latest question actually asked. Separate requested outcomes from premises, prior symptoms, safety conditions and references to an authorized procedure. A reported transition can answer an earlier state. A persistent symptom is a result. A partial reply must name a genuinely unanswered requested outcome in missing; never put an implication, premise or safety condition there. Copy one literal span covering the outcomes you credit. A negative result can fully answer a check. Keep every independently reported observation, especially the before and after of an intervention.
      Independently set diagnosis.status for the original fault. Use only current-turn evidence for that status. When the current turn reports a related finding without restating the original fault, use undetermined and omit symptom and test. An answer to a published check always needs part_replies with its actual IDs. A reported failure to close answers an open-or-closed check by meaning. Use persists when the technician reports it continues, cleared_in_test only when they report an actual successful functional test and the original symptom gone within that test, and undetermined otherwise. For persists copy the literal symptom evidence. For cleared_in_test copy separate literal symptom and test spans. A repair, a reading by itself, a future test or a reference is insufficient. This status never clears an unresolved safety check, certifies the repair or authorizes equipment use.
      When another observation would change the diagnosis, write one short objective naming the missing datum. When documentary evidence is needed, add short search terms for the relation you need the manual to establish. The query is a request for evidence, not a conclusion or an instruction. Use the current findings to decide the most informative branch. When the latest result already states that a symptom persists after an intervention, move to the unresolved cause. Do not make the already reported outcome the next objective. If a functional outcome was reported, write an objective only when an indispensable result remains, including any safety verification. Don't ask for another cycle to confirm a result already reported within its stated scope.
      An optional diagnostic check can become obsolete when new evidence makes its missing result immaterial. Use part_replies state obsolete only for an open part explicitly marked diagnostic, or an earlier diagnostic partial listed under diagnostic_obligations. Copy the new literal evidence in quote and explain in reason why the check is no longer needed. Use complete when the technician supplied the result. Keep an unanswered safety or unclassified check, and keep any unresolved conflict. Do not treat obsolete as a technician answer.
      Return only the requested keys. Omit optional fields that have no value. Keep observations and quoted evidence literal and concise.
    TEXT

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

    def initialize(status, symptom, test, objective, search)
      @status = status
      @symptom = symptom
      @test = test
      @objective = objective
      @search = search if objective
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
