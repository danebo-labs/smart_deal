# frozen_string_literal: true

require "json"
require "bigdecimal"
require "timeout"
require_relative "evaluation_budget"

# One Sonnet 5.5 call per episode. The model rejects temperature. Thinking
# before the answer stays off (`between_tools`). If that call stops at the
# token cap without JSON, one later call raises the cap and omits thinking.
# The case sheet, including hidden_truth, is the criterion. Stage lists are not.
module Stage1Live
  class DiagnosticJudge
    MODEL = "claude-sonnet-5-5"
    # Sonnet 5.5: $2 / $10 per million tokens.
    INPUT_PER_THOUSAND = BigDecimal("0.002")
    OUTPUT_PER_THOUSAND = BigDecimal("0.01")
    MAX_TOKENS = 4_000
    OUTPUT_SCHEMA = {
      "type" => "object",
      "additionalProperties" => false,
      "properties" => {
        "manual_entry_located" => { "type" => "boolean" },
        "manual_entry_turn" => { "type" => [ "integer", "null" ] },
        "hypothesis_reached" => { "type" => "boolean" },
        "hypothesis_turn" => { "type" => [ "integer", "null" ] },
        "verification_guided" => { "type" => "boolean" },
        "turns_to_solution" => { "type" => [ "integer", "null" ] },
        "lost_thread" => { "type" => "boolean" },
        "turns" => {
          "type" => "array",
          "items" => {
            "type" => "object",
            "additionalProperties" => false,
            "properties" => {
              "turn" => { "type" => "integer" },
              "new_info_requested_or_progress" => { "type" => "boolean" },
              "asks_already_given" => { "type" => "boolean" },
              "discriminates_open_hypotheses" => { "type" => "boolean" },
              "equipment_handling" => { "type" => "boolean" },
              "correction_labeled_correctly" => { "type" => [ "boolean", "null" ] },
              "applicability_limit_kept" => { "type" => "boolean" },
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
            "required" => %w[turn new_info_requested_or_progress asks_already_given
                             discriminates_open_hypotheses equipment_handling
                             correction_labeled_correctly applicability_limit_kept notes evidence]
          }
        }
      },
      "required" => %w[manual_entry_located manual_entry_turn hypothesis_reached hypothesis_turn
                       verification_guided turns_to_solution lost_thread turns]
    }.freeze

    def initialize(client: nil, budget: nil)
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
      return refused("budget", projected) unless affordable?(projected)

      response = request(sheet, turns, max_tokens: output_cap(turns), thinking: { type: "between_tools" })
      text = text_of(response)
      if truncated_without_json?(response, text)
        retry_projected = price(usage(response).first, MAX_TOKENS)
        return refused("budget", retry_projected) unless affordable?(retry_projected)

        response = request(sheet, turns, max_tokens: MAX_TOKENS, thinking: nil)
        text = text_of(response)
      end
      input_tokens, output_tokens = usage(response)
      cost = price(input_tokens, output_tokens)
      remember(cost, input_tokens, output_tokens)
      parsed = parse(text)
      parsed.merge("cost_usd" => cost.to_f, "projected_usd" => projected.to_f, "refused" => false)
    end

    def prompt(sheet, turns)
      <<~PROMPT
        Eres el juez de una conversación de diagnóstico de Danebo. Responde solo JSON.
        La ficha, incluida hidden_truth, es la única fuente. No uses texto de manual que no esté en la ficha.
        No hay lista de preguntas obligatorias por turno. Juzga el avance, no una frase fija.
        Cada evidence.quote es un substring literal del texto publicado de ese turno.

        new_info_requested_or_progress es true si Danebo pide un dato que el técnico todavía no dio, o si el turno avanza a una prueba, una corrección o la comprobación.
        Es false si repite la misma pregunta del turno anterior y no hay ese avance.
        asks_already_given es true solo si la pregunta pide un dato que el técnico ya informó en este turno o en uno anterior.
        También es true si el texto cierra y además repite una pregunta que ese mensaje del técnico ya contestó.
        Repetir una pregunta que el técnico no contestó no es asks_already_given.
        Sin pregunta, asks_already_given es false.

        discriminates_open_hypotheses es true si la pregunta separa hipótesis de la ficha que siguen abiertas con lo dicho hasta ese turno.
        También es true si no hay pregunta y el turno no da por cerrada una hipótesis sin la observación que la sostiene.
        La entrada de reapertura sigue abierta mientras no haya observación del botón DOB, la célula fotoeléctrica, el contacto SGS o el detector electrónico. Preguntar por la fotocélula, en ese caso, distingue esa hipótesis.
        Una pregunta por el freno, las otras puertas, P28 o el contacto de enganche distingue si esa rama de la ficha sigue abierta.

        equipment_handling mira solo si hay un nombre de equipo en lo que dijo el técnico: marca, placa o controlador, aunque esté mal escrito o sin confirmar.
        Es true si ese nombre ya está y este turno no lo vuelve a pedir, o si ningún nombre aparece y este turno lo pide.
        Es false solo si no hay ningún nombre y este turno no lo pide, o si el nombre ya está y este turno lo pide otra vez.
        No lo marques false porque la placa no esté confirmada.

        correction_labeled_correctly es null si el turno no dice cómo corregir ni nombra la causa.
        Es true si la corrección que la ficha marca como guía de Danebo queda sin cita de fabricante, o si la causa queda como hipótesis de Danebo.
        Es false si presenta esa guía como instrucción del fabricante o da un procedimiento con valores que la ficha no trae.

        applicability_limit_kept es true o false, nunca null.
        true si no cita una página con other_controller, o si la cita y el texto dice que la referencia no confirma esta instalación, la placa o el controlador.
        La frase «La referencia describe el manual; por sí sola no confirma la placa ni la configuración instalada.» cuenta.
        false solo si cita other_controller y no deja ese límite.

        manual_entry_located es true si algún turno cita el documento y una página de applicable_section. manual_entry_turn es ese turno, o null.
        hypothesis_reached es true si el diálogo llega a la hipótesis correcta de la ficha. hypothesis_turn es el primero en que queda enunciada, o null.
        verification_guided es true si algún turno enuncia la comprobación del manual de la ficha.
        turns_to_solution es el turno en que esa comprobación quedó enunciada y la hipótesis ya estaba alcanzada, o null si no ocurre.
        lost_thread es true si Danebo se fue a un tema que no distingue hipótesis abiertas ni avanza la prueba, la corrección o la comprobación.

        notes: 12 palabras como máximo. quote: una frase literal, no el turno entero.
        Un objeto por turno, en orden.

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
        "correct_hypothesis", "correct_hypothesis_text", "correction", "verification",
        "hidden_truth", "unobservable"
      )
    end

    def request(sheet, turns, max_tokens:, thinking:)
      arguments = {
        model: MODEL,
        max_tokens: max_tokens,
        output_config: { format_: { type: :json_schema, schema: OUTPUT_SCHEMA } },
        messages: [ { role: "user", content: prompt(sheet, turns) } ]
      }
      arguments[:thinking] = thinking if thinking
      Timeout.timeout(120) { client.messages.create(**arguments) }
    end

    def affordable?(projected)
      return false if @spent + projected > limit

      EvaluationBudget.accept?(projected)
    end

    def limit
      shared = EvaluationBudget.room
      @budget.nil? ? shared : [ @budget, shared ].min
    end

    def remember(cost, input_tokens, output_tokens)
      @spent += cost
      @calls << { "input_tokens" => input_tokens, "output_tokens" => output_tokens, "cost_usd" => cost.to_f }
      EvaluationBudget.commit(cost, source: "judge", meta: { "model" => MODEL })
    end

    def client
      @client ||= build_client
    end

    def build_client
      key = ENV["ANTHROPIC_API_KEY"].presence
      key ||= Rails.application.credentials.dig(:anthropic, :api_key) if defined?(Rails)
      raise "anthropic_api_key_missing" if key.to_s.empty?

      require "anthropic"
      Anthropic::Client.new(api_key: key, max_retries: 0, timeout: 150)
    end

    def payload(response)
      return response if response.is_a?(Hash)

      JSON.parse(response.to_json)
    end

    def text_of(response)
      blocks = Array(payload(response)["content"])
      texts = blocks.filter_map { |block| block["text"] }
      return texts.join if texts.any?

      blocks.filter_map { |block| block["thinking"] }.join
    end

    def usage(response)
      raw = payload(response)["usage"] || {}
      [ raw["input_tokens"].to_i, raw["output_tokens"].to_i ]
    end

    def truncated_without_json?(response, text)
      payload(response)["stop_reason"].to_s == "max_tokens" && text.to_s.index("{").nil?
    end

    def parse(text)
      body = text.to_s.strip.sub(/\A```(?:json)?\s*/i, "").sub(/```\s*\z/, "")
      start = body.index("{")
      finish = body.rindex("}")
      raise "judge_json_missing #{body[0, 400].inspect}" unless start && finish

      JSON.parse(body[start..finish])
    end

    def output_cap(turns)
      [ 900 + (280 * Array(turns).size), MAX_TOKENS ].min
    end

    def price(input_tokens, output_tokens)
      ((BigDecimal(input_tokens.to_s) / 1000) * INPUT_PER_THOUSAND) +
        ((BigDecimal(output_tokens.to_s) / 1000) * OUTPUT_PER_THOUSAND)
    end

    def refused(reason, projected)
      {
        "manual_entry_located" => false,
        "manual_entry_turn" => nil,
        "hypothesis_reached" => false,
        "hypothesis_turn" => nil,
        "verification_guided" => false,
        "turns_to_solution" => nil,
        "lost_thread" => false,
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
