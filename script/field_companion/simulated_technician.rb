# frozen_string_literal: true

require "json"
require "bigdecimal"
require "timeout"
require_relative "evaluation_budget"

# Field technician for a hidden case sheet. Haiku 5.5 on the Anthropic API.
# That model rejects temperature (`deprecated for this model`), so the call
# does not send it. Thinking is disabled: otherwise it spends the output cap
# and the field reply arrives empty. The sheet stays in this prompt. The text
# returned here is the only message the product receives. Photos are chosen
# here, not by the model.
module Stage1Live
  class SimulatedTechnician
    MODEL = "claude-haiku-5-5"
    MAX_TOKENS = 320
    # Haiku 5.5 short context: $0.10 / $0.50 per million tokens.
    INPUT_PER_THOUSAND = BigDecimal("0.0001")
    OUTPUT_PER_THOUSAND = BigDecimal("0.0005")
    GUIDE_WORDS = %w[guia umbral hoja obstaculo].freeze
    REVISION = "No repitas un mensaje idéntico al anterior. Si dijiste que todavía no observaste, revisaste, mediste o probaste y el resultado está en hidden_truth, hazlo ahora y reporta ese resultado. Si no está en la ficha, responde solo «No lo tengo.» y no agregues otro dato."
    SHEET_LEAKS = %w[0102 dfc dcl dob residuo umbral gecgb opmode fotocelula sgs].freeze

    def initialize(client: nil, budget: nil)
      @external_client = !client.nil?
      @client = client
      @budget = budget
      @spent = BigDecimal("0")
      @calls = []
    end

    attr_reader :spent, :calls, :last_prompt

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

      prompt = prompt_for(sheet, conversation, photo)
      text, cost = ask(prompt)
      announced = announcement?(text)
      fulfilled = fulfill_announced_probe(sheet, conversation, text)
      if fulfilled
        text = fulfilled
      elsif revise?(sheet, conversation, text)
        revised = "#{prompt}\n#{REVISION}"
        revised_cost = price((revised.length / 4.0).ceil, MAX_TOKENS)
        if (@spent + revised_cost <= limit) && EvaluationBudget.accept?(revised_cost)
          @last_prompt = revised
          replacement, extra = ask(revised)
          text = replacement
          cost += extra
        end
      end
      text = enforce_unknown(sheet, conversation, text)
      defects = cause_defects(sheet, last_danebo(conversation), text)
      {
        "text" => text, "photo_id" => photo, "refused" => false, "cost_usd" => cost.to_f,
        "cause_defects" => defects, "announcement" => announced
      }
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
      chars = prompt_for(sheet, conversation, photo).length
      price((chars / 4.0).ceil, MAX_TOKENS)
    end

    private

    def prompt_for(sheet, conversation, photo)
      @last_prompt = <<~PROMPT
        Responde como el técnico de terreno, en español, en primera persona. Una a tres frases.
        Algo de ruido de campo: breve, con una falta de tilde o un punto suelto. Sin listas.
        Solo dices lo que puedes observar. La causa no la dices por tu cuenta: solo informas el resultado del probe que corresponde a lo que te piden.
        Si Danebo pide observar, revisar, medir o probar algo cuyo resultado está en hidden_truth, en elements o en probes, lo haces en ese turno y reportas el resultado de la ficha. Da igual si viene como pregunta, como «¿qué tensión medís?», o como orden. No digas que todavía no lo hiciste.
        Si lo que piden no está en hidden_truth, o está en unobservable, responde solo «No lo tengo.» No agregues código, causa, medición ni el paso de next_if_no_question.
        No repitas un mensaje idéntico al anterior.
        Si Danebo sugiere una causa, una tensión o un componente que la ficha no te pide observar, no le sigas la corriente y no completes su hipótesis. Di que no lo tienes a la vista.
        Si el mensaje de Danebo no trae pregunta, haz lo próximo de next_if_no_question que todavía no hayas hecho.
        No inventes tensiones, códigos ni estados que no estén en la ficha.
        No pegues la ficha. No expliques que eres un simulador.
        #{photo_line(photo)}

        Ficha, solo para ti:
        #{JSON.generate(sheet.slice("hidden_truth", "unobservable", "equipment"))}

        Conversación hasta ahora. danebo es el asistente. technician eres tú:
        #{JSON.generate(conversation)}
      PROMPT
    end

    def ask(prompt)
      response = create(prompt)
      input_tokens, output_tokens = usage(response)
      cost = price(input_tokens, output_tokens)
      @spent += cost
      @calls << { "input_tokens" => input_tokens, "output_tokens" => output_tokens, "cost_usd" => cost.to_f, "model" => MODEL }
      EvaluationBudget.commit(cost, source: "technician", meta: { "model" => MODEL }) unless @external_client
      [ text_of(response).strip, cost ]
    end

    def revise?(sheet, conversation, text)
      return true if same_as_previous?(conversation, text)
      return false if reports_sheet_result?(sheet, text)
      return false if cause_defects(sheet, last_danebo(conversation), text).any?

      return true if off_sheet_fact?(last_danebo(conversation), fold(text))

      undone_check?(text) || dodge?(text)
    end

    # A question that is not a sheet probe does not get a sheet fact attached.
    # An unsolicited cause stays, so the episode still counts that defect.
    # Silence from Danebo is not a question: the next field step may name the finding.
    def enforce_unknown(sheet, conversation, text)
      question = last_danebo(conversation)
      return text unless question.to_s.include?("?")
      return text if asked_probe?(sheet, question)
      return text if cause_defects(sheet, question, text).any?
      return "No lo tengo." if off_sheet_fact?(question, fold(text))
      return text unless fold(text).include?("no lo tengo")
      return text if withholds_unknown?(question, text, sheet: sheet)

      "No lo tengo."
    end

    def off_sheet_fact?(question, answer)
      asked = fold(question)
      (%w[0102 opmode].any? { |token| answer.include?(token) && asked.exclude?(token) }) ||
        (answer.include?("se traba") && asked.exclude?("se traba"))
    end

    # A probe whose when-clause is what Danebo just asked. A token that
    # carries a digit matches even when it is shorter than four characters,
    # so a terminal such as P28 selects its probe. Ordinary short words do not.
    def probe_for(sheet, question)
      asked = fold(question)
      matches = Array(sheet.dig("hidden_truth", "probes")).filter_map do |probe|
        hits = probe_words(probe["when"]).select { |word| asked.include?(word) }
        next if hits.empty?

        [ hits.any? { |word| word.match?(/\d/) } ? 1 : 0, hits.map(&:length).max, probe ]
      end
      matches.max_by { |digit, length, _probe| [ digit, length ] }&.last
    end

    def asked_probe?(sheet, question)
      probe_for(sheet, question).present?
    end

    def probe_words(text)
      folded = fold(text)
      folded.scan(/[a-z0-9]{4,}/) | folded.scan(/[a-z]*\d[a-z0-9]*/)
    end

    # The model only announced the action Danebo already asked for. When that
    # action has a probe, the result replaces the announcement in this turn.
    # There is no second model call. The announcement stays a simulator defect.
    def fulfill_announced_probe(sheet, conversation, text)
      return unless announcement?(text)

      probe = probe_for(sheet, last_danebo(conversation))
      return unless probe
      return if reports_probe?(probe, text)

      probe["result"]
    end

    def announcement?(text)
      folded = fold(text)
      return false if folded.blank? || folded.include?("no lo tengo")
      return false if folded.match?(/\d/) && folded.match?(/vcc|volt|ohm|mm/)

      undone_check?(text) || folded.match?(/\b(?:lo hago ahora|lo hare|voy a|ahora lo)\b/)
    end

    def reports_probe?(probe, text)
      needle = fold(probe["result"]).gsub(/\s+/, " ")[0, 28]
      needle.length >= 20 && fold(text).include?(needle)
    end

    def reports_sheet_result?(sheet, text)
      answer = fold(text)
      Array(sheet.dig("hidden_truth", "probes")).any? do |probe|
        needle = fold(probe["result"]).gsub(/\s+/, " ")[0, 28]
        needle.length >= 20 && answer.include?(needle)
      end
    end

    def dodge?(text)
      folded = fold(text)
      return false if folded.include?("no lo tengo")

      folded.match?(/no lo estoy|no estoy leyendo|no te confirmo|no puedo confirmar|no tengo el|no tengo la|no tengo a la vista/)
    end

    def same_as_previous?(conversation, text)
      previous = conversation.reverse.find { |row| row["role"] == "technician" }
      return false if previous.nil? || text.empty?

      text == previous["text"].to_s.strip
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

    def undone_check?(text)
      folded = fold(text)
      return false if folded.include?("no lo tengo")

      folded.match?(/todavia no|no he medido|no lo he medido|no he revisado|no lo he revisado|no la he revisado|no he tocado/)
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

    def create(prompt)
      Timeout.timeout(60) do
        client.messages.create(
          model: MODEL, max_tokens: MAX_TOKENS, thinking: { type: "disabled" },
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
