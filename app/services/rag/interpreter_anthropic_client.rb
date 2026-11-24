# frozen_string_literal: true

module Rag
  # One Haiku 5.5 Messages call for the turn interpreter. The canonical
  # converse hash stays what TurnInterpreter builds. This client translates
  # it, forces turn_perception, and sends effort high without temperature
  # or a thinking block.
  class InterpreterAnthropicClient
    TIMEOUT = 30
    OUTPUT_CAP = 2_048

    def self.body_for(params)
      requested = inference_max_tokens(params)
      translated = InterpreterAnthropicAdapter.translate(
        params,
        model_id: TurnInterpreter::MODEL_ID,
        output_cap: [ requested, OUTPUT_CAP ].min
      )
      body = translated.fetch("body")
      if CheckOutcomeFlag.enabled?
        tool = body.fetch("tools").sole
        tool["strict"] = true
        tool["input_schema"] = strict_schema(tool.fetch("input_schema"))
      end
      body["output_config"] = { "effort" => TurnInterpreter::EFFORT }
      body
    end

    # The Messages grammar does not support length bounds. Keep their guidance
    # in the request and leave the limits enforced by Ruby perception.
    def self.strict_schema(schema)
      result = schema.except(:maxItems, :maxLength)
      result[:description] = "At most #{schema[:maxItems]} items." if schema[:maxItems]
      result[:description] = "At most #{schema[:maxLength]} characters." if schema[:maxLength]
      # A union type beside an enum is rejected: every enum member has to match
      # one declared type, and null plus string is not one type. The enum,
      # including null, is the constraint. Live refusal 20261124T122918Z.
      result.delete(:type) if result[:enum] && result[:type].is_a?(Array)
      result[:items] = strict_schema(schema[:items]) if schema[:items]
      if schema[:properties]
        result[:properties] = schema[:properties].transform_values { |property| strict_schema(property) }
      end
      result
    end
    private_class_method :strict_schema

    def self.inference_max_tokens(params)
      inference = params[:inference_config] || params["inference_config"] || {}
      (inference[:max_tokens] || inference["max_tokens"]).to_i
    end

    def initialize(client: nil)
      @client = client || build_client
    end

    def converse(params)
      body = self.class.body_for(params)
      observed = Rag::LocalPassLedger.protect!(
        operation: "converse",
        model_id: TurnInterpreter::TRACKING_MODEL_ID,
        input_tokens: Rag::LocalPassLedger.text_chars(body),
        output_tokens: body["max_tokens"].to_i
      ) do
        native = @client.messages.create(**body.deep_symbolize_keys)
        InterpreterAnthropicAdapter.normalize(self.class.native_hash(native))
      end
      Rag::LocalPassLedger.settle_usage!(observed, model_id: TurnInterpreter::TRACKING_MODEL_ID)
      observed
    end

    # The SDK keeps nested blocks as model objects and enums as symbols;
    # its JSON is the wire shape the adapter reads.
    def self.native_hash(response)
      return InterpreterAnthropicAdapter.scrub(response) if response.is_a?(Hash)

      InterpreterAnthropicAdapter.scrub(JSON.parse(response.to_json))
    end

    private

    def build_client
      key = ENV["ANTHROPIC_API_KEY"].presence || Rails.application.credentials.dig(:anthropic, :api_key)
      raise BedrockRagService::BedrockServiceError, "anthropic_api_key_missing" if key.blank?

      Anthropic::Client.new(api_key: key, max_retries: 0, timeout: TIMEOUT)
    end
  end
end
