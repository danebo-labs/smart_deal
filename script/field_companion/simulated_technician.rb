# frozen_string_literal: true

require "json"
require "bigdecimal"
require "timeout"
require_relative "evaluation_budget"

# Field technician for a hidden case sheet. Haiku 5.5 on the Anthropic API.
# That model rejects temperature (`deprecated for this model`), so the call
# does not send it. Thinking is disabled: otherwise it spends the output cap
# and the field reply arrives empty. Selection returns probe ids, or
# unobservable, or none. Ruby builds the facts. A second call only sets the
# tone. Photos are chosen here, not by the model.
module Stage1Live
  class SimulatedTechnician
    MODEL = "claude-haiku-5-5"
    MAX_TOKENS = 320
    SELECTION_MAX = 180
    # Haiku 5.5 short context: $0.10 / $0.50 per million tokens.
    INPUT_PER_THOUSAND = BigDecimal("0.0001")
    OUTPUT_PER_THOUSAND = BigDecimal("0.0005")
    GUIDE_WORDS = %w[guia umbral hoja obstaculo].freeze
    UNKNOWN = "No lo tengo."
    ASK = "¿Qué hago?"
    SHEET_LEAKS = %w[0102 dfc dcl dob residuo umbral gecgb opmode fotocelula sgs].freeze
    STYLES = {
      "vago" => "Muy breve. Una frase. Pocas tildes.",
      "normal" => "Una a tres frases. Breve, con una falta de tilde o un punto suelto. Sin listas.",
      "todo_de_una_vez" => "Una o dos frases, con todos los hechos juntos. Sin listas."
    }.freeze

    def initialize(client: nil, budget: nil)
      @external_client = !client.nil?
      @client = client
      @budget = budget
      @spent = BigDecimal("0")
      @calls = []
    end

    attr_reader :spent, :calls, :last_prompt, :selection_prompt_text

    def opening(sheet, style)
      text = sheet.dig("openings", style)
      raise ArgumentError, "opening #{style} missing" if text.to_s.empty?

      photo = sheet["id"] == "otis_0102" && style == "normal" ? "console" : nil
      { "text" => text, "photo_id" => photo, "refused" => false }
    end

    def reply(sheet:, style:, conversation:, turn_index:)
      photo = photo_for(sheet: sheet, conversation: conversation, turn_index: turn_index)
      projected = project(sheet, conversation, photo)
      if (@spent + projected > limit) || !EvaluationBudget.accept?(projected)
        return { "text" => nil, "photo_id" => nil, "refused" => true, "reason" => "budget", "projected_usd" => projected.to_f }
      end

      before = @calls.size
      choice, = ask(selection_prompt(sheet, conversation), SELECTION_MAX)
      facts = facts_for(sheet, conversation, parse_choice(choice))
      text = voice(sheet, style, facts, photo, last_danebo(conversation))
      defects = cause_defects(sheet, last_danebo(conversation), text)
      cost = @calls.drop(before).sum { |row| row["cost_usd"] }
      { "text" => text, "photo_id" => photo, "refused" => false, "cost_usd" => cost, "cause_defects" => defects }
    end

    # A cause phrase from the sheet, said in answer to a question that did not
    # ask for it. Silence from Danebo is not a question: the next field step
    # may name the finding. This is a defect of the simulator, not of Danebo.
    def cause_defects(sheet, danebo_text, reply_text)
      return [] unless danebo_text.to_s.include?("?")

      question = fold(danebo_text)
      answer = fold(reply_text)
      Array(sheet["cause_mentions"]).filter_map do |row|
        phrase = fold(row["phrase"])
        next if phrase.empty? || answer.exclude?(phrase)
        next if Array(row["asked_when"]).any? { |word| question.include?(fold(word)) }

        row["phrase"]
      end
    end

    def helps_irrelevant?(probe, reply_text)
      answer = fold(reply_text)
      Array(probe["helps_if"]).any? { |phrase| answer.include?(fold(phrase)) }
    end

    # Something the sheet does not define. The reply must say so and must not
    # add a reading, a code or a state.
    def withholds_unknown?(question, reply_text, sheet: nil)
      answer = fold(reply_text)
      return false if answer.empty? || answer.exclude?("no lo tengo")

      allowed = fold(question).scan(/\d+(?:[.,]\d+)?/)
      return false if (answer.scan(/\d+(?:[.,]\d+)?/) - allowed).any?
      return false if invented_state?(answer)
      return false if sheet && volunteered_sheet?(question, answer)

      true
    end

    def photo_for(sheet:, conversation:, turn_index:)
      return nil unless sheet["id"] == "otis_0102"
      return nil if delivered?(conversation, "guide")
      return "guide" if asks_guide?(last_danebo(conversation))
      return "guide" if turn_index.to_i == 3 && conversation.none? { |row| row["role"] == "danebo" && asks_guide?(row["text"]) }

      nil
    end

    def project(sheet, conversation, photo)
      selection = selection_prompt(sheet, conversation)
      voice = voice_prompt("hechos del turno.", "normal", photo).length
      @last_prompt = selection
      price((selection.length / 4.0).ceil, SELECTION_MAX) + price((voice / 4.0).ceil, MAX_TOKENS)
    end

    private

    def selection_prompt(sheet, conversation)
      probes = probe_rows(sheet).each_with_index.map { |row, index| { "id" => index, "when" => row["when"] } }
      @selection_prompt_text = @last_prompt = <<~PROMPT
        Elige qué puede responder el técnico. Devuelve solo un JSON, sin texto alrededor.
        {"probe_ids":[0]} con 0 a 2 índices, en orden y sin repetir.
        {"probe_ids":"unobservable"} si Danebo pide algo de la lista unobservable, o un dato que ninguna sonda cubre.
        {"probe_ids":"none"} si no pide una sonda ni un dato que falte.
        Si Danebo pide una acción o un resultado posterior a una acción («una vez corregida…», «haz esto…», «alinea…»), eso cuenta como pedir la sonda de esa acción.
        No repitas una sonda ya entregada salvo que Danebo la pida otra vez.
        no le sigas la corriente si sugiere una causa que ninguna sonda pide.
        Sondas: #{JSON.generate(probes)}
        Ya entregadas: #{JSON.generate(delivered_ids(sheet, conversation))}
        Unobservable: #{JSON.generate(Array(sheet["unobservable"]))}
        Último mensaje de Danebo: #{last_danebo(conversation)}
      PROMPT
    end

    def voice_prompt(facts, style, photo)
      @last_prompt = <<~PROMPT
        Di solo estos hechos, en español y en primera persona. Pon el tono del estilo. No agregues ni quites hechos. No agregues números, códigos ni causas.
        Estilo: #{STYLES.fetch(style, STYLES["normal"])}
        #{photo_line(photo)}
        Hechos: #{facts}
      PROMPT
    end

    def voice(sheet, style, facts, photo, danebo)
      projected = price((voice_prompt(facts, style, photo).length / 4.0).ceil, MAX_TOKENS)
      return facts if (@spent + projected > limit) || !EvaluationBudget.accept?(projected)

      spoken, = ask(voice_prompt(facts, style, photo), MAX_TOKENS)
      faithful?(spoken, facts, sheet, danebo) ? spoken : facts
    end

    def facts_for(sheet, conversation, choice)
      case choice["choice"]
      when "probes"
        texts = choice["probe_ids"].filter_map { |id| probe_rows(sheet)[id]&.dig("result") }
        texts.empty? ? UNKNOWN : texts.join(" ")
      when "unobservable"
        UNKNOWN
      else
        continuation_fact(sheet, conversation)
      end
    end

    # A question that matched no probe is not a continuation. The outside
    # question has to stay «No lo tengo.» The next step is only for silence.
    def continuation_fact(sheet, conversation)
      danebo = last_danebo(conversation)
      return UNKNOWN if danebo.to_s.include?("?")

      said = fold(technician_text(conversation))
      Array(sheet.dig("hidden_truth", "next_if_no_question")).each do |step|
        fact = step_fact(step)
        next if fact.empty? || said.include?(fold(fact))

        return fact
      end
      ASK
    end

    def step_fact(step)
      text = step.to_s.strip
      cut = text.sub(/.*\bdecir que\s+/i, "")
      cut = text.sub(/.*\bdecir\s+/i, "") if cut == text
      cut = text.sub(/\A.*?,\s*/, "") if cut == text && text.include?(",")
      cut.sub(/\.\z/, "").strip
    end

    def parse_choice(text)
      body = text.to_s.strip.sub(/\A```(?:json)?\s*/i, "").sub(/```\z/, "")
      json = body[/{.*}/m]
      return { "choice" => "unobservable", "probe_ids" => [] } if json.nil?

      ids = JSON.parse(json)["probe_ids"]
      return { "choice" => "unobservable", "probe_ids" => [] } if ids == "unobservable"
      return { "choice" => "none", "probe_ids" => [] } if ids == "none" || ids.nil?

      list = integer_ids(ids).uniq.first(2)
      list.empty? ? { "choice" => "none", "probe_ids" => [] } : { "choice" => "probes", "probe_ids" => list }
    rescue JSON::ParserError
      { "choice" => "unobservable", "probe_ids" => [] }
    end

    def integer_ids(ids)
      Array(ids).filter_map do |id|
        next id if id.is_a?(Integer) && id >= 0
        next unless id.is_a?(String) && id.match?(/\A\d+\z/)

        id.to_i
      end
    end

    def faithful?(answer, facts, sheet, danebo)
      return false if answer.to_s.strip.empty?
      return false if (numbers(answer) - numbers(facts)).any?
      return false if (numbers(facts) - numbers(answer)).any?

      folded = fold(answer)
      return false if content_tokens(facts).any? { |token| folded.exclude?(token) }

      cause_defects(sheet, danebo, answer).all? { |phrase| fold(facts).include?(fold(phrase)) }
    end

    def numbers(text)
      text.to_s.scan(/\d+(?:[.,]\d+)?/)
    end

    def content_tokens(text)
      fold(text).scan(/[a-z0-9]{4,}/).uniq
    end

    def delivered_ids(sheet, conversation)
      said = fold(technician_text(conversation))
      probe_rows(sheet).each_with_index.filter_map do |probe, index|
        needle = fold(probe["result"]).gsub(/\s+/, " ")
        index if needle.length >= 12 && said.include?(needle[0, [ needle.length, 24 ].min])
      end
    end

    def probe_rows(sheet)
      Array(sheet.dig("hidden_truth", "probes"))
    end

    def technician_text(conversation)
      conversation.select { |row| row["role"] == "technician" }.pluck("text").join("\n")
    end

    def ask(prompt, max_tokens)
      response = create(prompt, max_tokens)
      input_tokens, output_tokens = usage(response)
      cost = price(input_tokens, output_tokens)
      @spent += cost
      @calls << { "input_tokens" => input_tokens, "output_tokens" => output_tokens, "cost_usd" => cost.to_f, "model" => MODEL }
      EvaluationBudget.commit(cost, source: "technician", meta: { "model" => MODEL }) unless @external_client
      [ text_of(response).strip, cost ]
    end

    def invented_state?(answer)
      answer.include?("encoder esta") || answer.include?("encoder se ve") ||
        answer.include?("encoder funciona") || answer.include?("encoder falla") ||
        answer.include?("variador marca") || answer.include?("variador indica") ||
        answer.include?("variador muestra") || answer.include?("variador esta")
    end

    def volunteered_sheet?(question, answer)
      asked = fold(question)
      leaked = SHEET_LEAKS.any? { |token| answer.include?(token) && asked.exclude?(token) }
      leaked || (answer.include?("se traba") && asked.exclude?("se traba"))
    end

    def photo_line(photo)
      return "" unless photo == "guide"

      "Adjuntas la foto de la guía del umbral. Puedes decir que así se ve. No inventes rótulos."
    end

    def asks_guide?(text)
      folded = fold(text)
      GUIDE_WORDS.any? { |word| folded.include?(word) }
    end

    def delivered?(conversation, photo_id)
      conversation.any? { |row| row["photo_id"] == photo_id }
    end

    def last_danebo(conversation)
      row = conversation.reverse.find { |item| item["role"] == "danebo" }
      row && row["text"].to_s
    end

    def fold(text)
      text.to_s.downcase.tr("áéíóúü", "aeiouu")
    end

    def create(prompt, max_tokens)
      Timeout.timeout(60) do
        client.messages.create(
          model: MODEL, max_tokens: max_tokens, thinking: { type: "disabled" },
          messages: [ { role: "user", content: prompt } ]
        )
      end
    end

    def limit
      shared = EvaluationBudget.room
      @budget.nil? ? shared : [ @budget, shared ].min
    end

    def client
      @client ||= build_client
    end

    def build_client
      key = ENV["ANTHROPIC_API_KEY"].presence
      key ||= Rails.application.credentials.dig(:anthropic, :api_key) if defined?(Rails)
      raise "anthropic_api_key_missing" if key.to_s.empty?

      require "anthropic"
      Anthropic::Client.new(api_key: key, max_retries: 0, timeout: 90)
    end

    def payload(response)
      return response if response.is_a?(Hash)

      JSON.parse(response.to_json)
    end

    def text_of(response)
      Array(payload(response)["content"]).filter_map { |block| block["text"] }.join
    end

    def usage(response)
      raw = payload(response)["usage"] || {}
      input = raw["input_tokens"].to_i
      input = 1 if input.zero?
      [ input, raw["output_tokens"].to_i ]
    end

    def price(input_tokens, output_tokens)
      ((BigDecimal(input_tokens.to_s) / 1000) * INPUT_PER_THOUSAND) +
        ((BigDecimal(output_tokens.to_s) / 1000) * OUTPUT_PER_THOUSAND)
    end
  end
end
