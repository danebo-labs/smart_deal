# frozen_string_literal: true

module FieldCases
  # The composer holds the clip for its local retry. Only an explicit send
  # through AdmitTurn writes the transcript to the case.
  class Transcribe
    FORMATS = { "audio/webm" => "webm", "audio/mp4" => "m4a", "audio/ogg" => "ogg" }.freeze
    MAX_BYTES = 2.megabytes
    DURATION_MS = 800..45_000
    PROVIDER = "groq"
    TIMEOUT_SECONDS = 10

    def self.call(account:, user:, field_case_id:, audio:, duration_ms:, stt: nil)
      refusal = Guard.gate(account:, user:)
      return refusal if refusal

      unless field_case_id.nil? || field_case_id == ""
        id = Integer(field_case_id.to_s, exception: false)
        return Result.new(:not_found) unless id&.positive?

        kase = FieldCase.find_by(id:, account:, user:)
        return Result.new(:not_found) unless kase
        return Result.new(:conflict, error: :not_resumable) unless kase.resumable?
      end

      duration = Integer(duration_ms.to_s, exception: false)
      return Result.new(:invalid, error: :duration) unless duration && DURATION_MS.cover?(duration)

      extension = audio_extension(audio)
      return Result.new(:invalid, error: :audio) unless extension
      return Result.new(:unavailable, error: :stt_unavailable) unless stt || SpeechToText::Client.configured?(PROVIDER)

      stt ||= SpeechToText::Client.for(PROVIDER)
      bytes = audio.read
      result = stt.transcribe_audio(
        audio: bytes, filename: "dictado.#{extension}", language: SpeechToText::DEFAULT_LANGUAGE,
        duration_hint_seconds: duration.fdiv(1000), prompt: jargon_prompt(kase, account),
        timeout_seconds: TIMEOUT_SECONDS
      )
      transcript = result.text
      audit_id = record_usage(result, account:, user:, kase:, duration:, bytes:, audio:, extension:)
      unless transcript.is_a?(String)
        return Result.new(:provider_error, error: :stt_failed)
      end
      return Result.new(:invalid, error: :transcript) unless transcript.blank? || Payload.voice_raw_ok?(transcript)

      Result.new(:ok, payload: { "text" => transcript.presence || "", "dictation_id" => audit_id }.compact)
    rescue SpeechToText::ConfigurationError
      Result.new(:unavailable, error: :stt_unavailable)
    rescue SpeechToText::ProviderError, Timeout::Error, SocketError, IOError, SystemCallError, OpenSSL::SSL::SSLError
      Result.new(:provider_error, error: :stt_failed)
    end

    def self.record_usage(result, account:, user:, kase:, duration:, bytes:, audio:, extension:)
      return unless result.is_a?(SpeechToText::Result)

      id = "dictation:#{SecureRandom.uuid}"
      seconds = result.duration_seconds.presence || duration.fdiv(1000)
      cost = SpeechToText::Pricing.estimate_usd(provider: result.provider, duration_seconds: seconds, model: result.model)
      archive = DictationAudio.capture(account:, user:, id:, bytes:, extension:, content_type: audio.content_type.to_s.split(';').first)
      saved = PilotUsageLog.log(DictationAudio::EVENT, account_id: account.id, user_id: user.id, field_case_id: kase&.id,
        correlation_id: id, provider: result.provider, model: result.model, duration_seconds: seconds,
        billed_seconds: SpeechToText::Pricing.billed_seconds(provider: result.provider, duration_seconds: seconds),
        cost:, pricing_version: SpeechToText::Pricing::VERSION, **provider_tokens(result.raw), **archive)
      id if saved
    end
    private_class_method :record_usage

    def self.provider_tokens(raw)
      usage = raw.is_a?(Hash) ? raw["usage"] : nil
      return {} unless usage.is_a?(Hash)

      values = { input_tokens: usage["input_tokens"] || usage["prompt_tokens"],
                 output_tokens: usage["output_tokens"] || usage["completion_tokens"], total_tokens: usage["total_tokens"] }
      values.select { |_, value| value.is_a?(Integer) && value >= 0 }
    end
    private_class_method :provider_tokens

    def self.audio_extension(audio)
      return unless audio.is_a?(ActionDispatch::Http::UploadedFile) && audio.size.between?(1, MAX_BYTES)

      FORMATS[audio.content_type.to_s.split(";").first]
    end
    private_class_method :audio_extension

    def self.jargon_prompt(kase, account)
      state = kase&.technical_state
      # Case history is durable. As in TurnContext, its episode is active
      # again when the technician resumes the case.
      episode = Rag::ActiveEpisode.parse(state&.merge("updated_at" => Time.current.iso8601))
      focus = Pins.resolve(kase&.document_focus || [], account:) || []
      if focus.any?
        documents = KbDocument.where(id: focus.pluck("kb_document_id")).select(:id, :aliases, :display_name).index_by(&:id)
      end
      aliases = focus.flat_map do |pin|
        document = documents[pin.fetch("kb_document_id")]
        next [] unless document

        document.simplest_display_aliases(1).presence || [ document.display_name ]
      end
      SpeechToText::JargonPrompt.for_field_case(
        identifiers: episode.identifiers.pluck("value"), aliases:,
        question: episode.pending_question&.dig("shown", "question") || episode.pending_question&.dig("question")
      )
    end
    private_class_method :jargon_prompt
  end
end
