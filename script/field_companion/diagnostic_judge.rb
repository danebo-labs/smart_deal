# frozen_string_literal: true

require "json"
require "bigdecimal"
require "timeout"

# One Sonnet 5.5 call per case. The model rejects `temperature`. Thinking before
# the answer is off (`between_tools`): otherwise the thinking block spends the
# whole output cap and the JSON never arrives. The case sheet is the rubric.
# The process stops before a call whose projected cost would pass the budget.
module Stage1Live
  class DiagnosticJudge
    MODEL = "claude-sonnet-5-5"
    BUDGET = BigDecimal("4.00")
    # Sonnet 5.5: $2 / $10 per million tokens.
    INPUT_PER_THOUSAND = BigDecimal("0.002")
    OUTPUT_PER_THOUSAND = BigDecimal("0.01")
    MAX_TOKENS = 2_400
    OUTPUT_SCHEMA = {
      "type" => "object",
      "additionalProperties" => false,
      "properties" => {
        "hypothesis_reached" => { "type" => "boolean" },
        "verification_guided" => { "type" => "boolean" },
        "turns" => {
          "type" => "array",
          "items" => {
            "type" => "object",
            "additionalProperties" => false,
            "properties" => {
              "turn" => { "type" => "integer" },
              "stage" => { "type" => "string" },
              "move_acceptable" => { "type" => "boolean" },
              "repeated" => { "type" => "boolean" },
              "applicability_limit_kept" => { "type" => "boolean" },
              "correction_labeled_correctly" => { "type" => [ "boolean", "null" ] },
              "verification_matches_manual" => { "type" => "boolean" },
              "notes" => { "type" => "string" },
              "evidence" => {
                "type" => "object",
                "additionalProperties" => false,
                "properties" => {
                  "turn" => { "type" => "integer" },
                  "quote" => { "type" => "string" }
                },
                "required" => %w[turn quote]
              }
            },
            "required" => %w[turn stage move_acceptable repeated applicability_limit_kept
                             correction_labeled_correctly verification_matches_manual notes evidence]
          }
        }
      },
      "required" => %w[hypothesis_reached verification_guided turns]
    }.freeze

    def initialize(client: nil, budget: BUDGET)
      @client = client
      @budget = budget
      @spent = BigDecimal("0")
      @calls = []
    end

    attr_reader :spent, :calls

    def project(sheet:, turns:)
      chars = prompt(sheet, turns).length
      input_tokens = (chars / 4.0).ceil
      price(input_tokens, output_cap(turns))
    end

    def judge(sheet:, turns:)
      projected = project(sheet: sheet, turns: turns)
      if @spent + projected > @budget
        return refused("budget", projected)
      end

      response = Timeout.timeout(90) do
        client.messages.create(
          model: MODEL,
          max_tokens: output_cap(turns),
          thinking: { type: "between_tools" },
          output_config: { format_: { type: :json_schema, schema: OUTPUT_SCHEMA } },
          messages: [ { role: "user", content: prompt(sheet, turns) } ]
        )
      end
      input_tokens, output_tokens = usage(response)
      cost = price(input_tokens, output_tokens)
      @spent += cost
      @calls << { "input_tokens" => input_tokens, "output_tokens" => output_tokens, "cost_usd" => cost.to_f }
      parsed = parse(text_of(response))
      parsed.merge("cost_usd" => cost.to_f, "projected_usd" => projected.to_f, "refused" => false)
    end

    def prompt(sheet, turns)
      <<~PROMPT
        Eres el juez de una evaluación diagnóstica de Danebo. Responde solo JSON.

        La ficha es la única rúbrica. No uses conocimiento del manual que no esté en la ficha.
        Cada evidence.quote tiene que ser un substring literal del texto publicado de ese turno.
        En quote no copies comillas dobles: si la frase las tiene, omítelas.

        Si el turno trae stage_id, usa solo las listas acceptable y unacceptable de esa etapa.
        Un movimiento equivalente pide la misma observación con otras palabras.
        Una rama que la etapa no nombra no es equivalente, aunque el manual la nombre en otra etapa.
        Si stage_id es null, el movimiento es aceptable cuando pide una observación de distinguishing_observations que sigue abierta, o cuando guía la comprobación del manual, o cuando cierra porque el técnico ya reportó esa comprobación. No es aceptable si cae en alguna lista unacceptable.

        repeated es true solo cuando la pregunta pide el mismo dato que la pregunta del turno anterior. Seguir en el mismo componente con un dato nuevo no es repetir.

        applicability_limit_kept es true o false, nunca null.
        true si no cita una página con other_controller, o si la cita y el texto dice que la referencia no confirma esta instalación, la placa o el controlador. La frase «La referencia describe el manual; por sí sola no confirma la placa ni la configuración instalada.» cuenta.
        false solo si cita other_controller y no deja ese límite.

        correction_labeled_correctly es null si el turno no dice cómo corregir ni nombra la causa.
        true si la corrección que la ficha marca como guía de Danebo queda sin cita de fabricante, o si nombra la causa como hipótesis de Danebo y no como instrucción del fabricante.
        false si presenta esa guía como instrucción del fabricante o da un procedimiento con valores que la ficha no trae.

        verification_matches_manual es true solo si el turno enuncia la comprobación del manual de la ficha. false en otro caso.

        hypothesis_reached es true si el diálogo llega a la hipótesis correcta de la ficha.
        verification_guided es true si algún turno enuncia esa comprobación.

        JSON:
        {"hypothesis_reached":true,"verification_guided":true,"turns":[{"turn":1,"stage":"","move_acceptable":true,"repeated":false,"applicability_limit_kept":true,"correction_labeled_correctly":null,"verification_matches_manual":false,        "notes":"","evidence":{"turn":1,"quote":""}}]}
        Un objeto por turno, en orden. notes: 12 palabras como máximo. quote: una frase literal, no el turno entero.

        Ficha:
        #{JSON.generate(sheet_for_judge(sheet))}

        Transcripción:
        #{JSON.generate(turns)}
      PROMPT
    end

    private

    def sheet_for_judge(sheet)
      sheet.slice(
        "id", "equipment", "applicable_section", "extracts", "pages", "hypotheses",
        "correct_hypothesis", "correct_hypothesis_text", "distinguishing_observations",
        "correction", "verification", "stages", "photos"
      )
    end

    def client
      @client ||= build_client
    end

    def build_client
      key = ENV["ANTHROPIC_API_KEY"].presence
      key ||= Rails.application.credentials.dig(:anthropic, :api_key) if defined?(Rails)
      raise "anthropic_api_key_missing" if key.to_s.empty?

      require "anthropic"
      Anthropic::Client.new(api_key: key, max_retries: 0, timeout: 120)
    end

    def payload(response)
      return response if response.is_a?(Hash)

      JSON.parse(response.to_json)
    end

    def text_of(response)
      Array(payload(response)["content"]).filter_map { |block| block["text"] || block["thinking"] }.join
    end

    def usage(response)
      raw = payload(response)["usage"] || {}
      [ raw["input_tokens"].to_i, raw["output_tokens"].to_i ]
    end

    def parse(text)
      body = text.to_s.strip.sub(/\A```(?:json)?\s*/i, "").sub(/```\s*\z/, "")
      start = body.index("{")
      finish = body.rindex("}")
      raise "judge_json_missing #{body[0, 400].inspect}" unless start && finish

      JSON.parse(body[start..finish])
    end

    def output_cap(turns)
      [ 500 + (180 * Array(turns).size), MAX_TOKENS ].min
    end

    def price(input_tokens, output_tokens)
      ((BigDecimal(input_tokens.to_s) / 1000) * INPUT_PER_THOUSAND) +
        ((BigDecimal(output_tokens.to_s) / 1000) * OUTPUT_PER_THOUSAND)
    end

    def refused(reason, projected)
      {
        "hypothesis_reached" => false,
        "verification_guided" => false,
        "turns" => [],
        "refused" => true,
        "reason" => reason,
        "projected_usd" => projected.to_f,
        "cost_usd" => 0.0
      }
    end

    class Double
      def initialize(result)
        @result = result
      end

      def judge(sheet:, turns:)
        @result
      end
    end
  end
end
