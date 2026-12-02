# frozen_string_literal: true

require "test_helper"
require_relative "../../support/field_case_history_helper"

class FieldCases::TranscribeTest < ActiveSupport::TestCase
  include FieldCaseHistoryHelper

  RAW = "  Medí 12 V en XJ-2.  "
  AUDIO = "grabación de prueba".b.freeze

  test "returns the Groq transcript verbatim and records attributed usage without changing the case" do
    kase = open_case
    manual = kb_documents(:manual_uno)
    manual.update!(aliases: [ "Maniobra de prueba" ])
    assert FieldCases::Pins.change(account: kase.account, user: kase.user,
      field_case_id: kase.id, document_id: manual.id).ok?
    episode = Rag::ActiveEpisode.open(correlation_id: "query:1", now: 2.days.ago)
    episode.episode_id = kase.episode_id
    episode.append_identifier!("XJ-2", correlation_id: "query:1")
    episode.pending_question = { "type" => "documented_context", "question" => "¿Cuánto mide en el terminal de cierre?", "targets" => [] }
    kase.update!(technical_state: episode.to_h)

    requests = []
    http = Object.new
    http.define_singleton_method(:request) do |request|
      requests << request
      Struct.new(:code, :body).new("200", { text: RAW }.to_json)
    end
    original = kase.reload.attributes

    isolate_env("STT_JARGON_PROMPT", nil) do
      isolate_env("GROQ_API_KEY", "fake-key") do
        stt = SpeechToText::Client.for("groq", client: http)
        result = transcribe(kase, stt:, duration_ms: "800")
        assert result.ok?
        assert_equal RAW, result.payload["text"]
        event = PilotEvent.find_by!(event: "voice_transcription", correlation_id: result.payload.fetch("dictation_id"))
        assert_equal [ kase.account_id, kase.user_id, kase.id ], [ event.account_id, event.user_id, event.payload["field_case_id"] ]
        assert_equal 0.8, event.payload["duration_seconds"]
        assert_equal 10, event.payload["billed_seconds"]
        assert_equal 0.000111, event.payload["cost"]
        assert_equal "uncaptured", event.payload["audio_status"]
        assert_not event.payload.key?("total_tokens")
      end
    end
    request = requests.sole
    assert_equal "api.groq.com", request.uri.host
    assert_includes request.body, "dictado.webm"
    assert_includes request.body, AUDIO
    assert_includes request.body, "name=\"language\"\r\n\r\nes\r\n"
    prompt = request.body[/name="prompt"\r\n\r\n(.*?)\r\n/n, 1].force_encoding("UTF-8")
    assert_includes prompt, "XJ-2"
    assert_includes prompt, "Maniobra de prueba"
    assert_includes prompt, "terminal de cierre"
    assert_operator prompt.bytesize, :<=, SpeechToText::JargonPrompt::FIELD_MAX_BYTES
    assert_empty kase.field_turns
    assert_equal original, kase.reload.attributes
  end

  test "caps long multibyte context and keeps certification jargon as configured" do
    isolate_env("STT_JARGON_PROMPT", "Texto de certificación.") do
      prompt = SpeechToText::JargonPrompt.for_field_case(
        identifiers: Array.new(5) { |i| "#{i}#{'ñ' * 100}" },
        aliases: Array.new(5) { |i| "#{i}#{'ü' * 100}" },
        question: "á" * 200
      )
      assert_includes prompt, "Comprobación activa"
      assert prompt.valid_encoding?
      assert_operator prompt.bytesize, :<=, 480
      assert_equal "Texto de certificación.", SpeechToText::JargonPrompt.text
    end
    isolate_env("STT_JARGON_PROMPT", "") do
      assert_empty SpeechToText::JargonPrompt.for_field_case(identifiers: [], aliases: [], question: nil)
    end
  end

  test "rejects short, long or unsupported clips before using STT" do
    kase = open_case
    unusable_client = Object.new

    [ nil, "799", "45001", "1.5" ].each do |duration_ms|
      assert_equal :duration, transcribe(kase, stt: unusable_client, duration_ms:).error
    end
    assert_equal :audio, transcribe(kase, stt: unusable_client, audio: upload("text/plain")).error
    assert_equal :audio, transcribe(kase, stt: unusable_client, audio: nil).error
  end

  test "accepts 45 seconds, stores only measured provider usage and links the edited submission" do
    kase = open_case
    stt = Object.new
    stt.define_singleton_method(:transcribe_audio) do |**request|
      SpeechToText::Result.new(text: RAW, duration_seconds: request.fetch(:duration_hint_seconds), provider: "groq",
        model: "whisper-large-v3-turbo", raw: { "usage" => { "input_tokens" => 18, "output_tokens" => 7 } })
    end
    result = transcribe(kase, stt:, duration_ms: "45000")
    assert result.ok?
    id = result.payload.fetch("dictation_id")
    event = PilotEvent.find_by!(correlation_id: id)
    assert_equal [ 45, 0.0005, 18, 7 ], event.payload.values_at("duration_seconds", "cost", "input_tokens", "output_tokens")
    edited = "Medí 12,4 V."
    turn = admit(kase, message: edited, voice_raw: { "raw" => RAW, "dictation_ids" => [ id ] }).turn
    assert_equal({ "raw" => RAW, "sent" => edited, "dictation_ids" => [ id ] }, turn.attachment.fetch("voice"))
  end

  test "admits the edited text and voice metadata together and makes retries idempotent" do
    kase = open_case
    text = "Medí 12,4 V en XJ-2."
    options = { message: text, client_submission_id: "voice-submission", voice_raw: RAW }

    first = admit(kase, **options)
    assert first.created?
    assert_equal "text", first.turn.kind
    assert_equal text, first.turn.message
    assert_equal({ "voice" => { "raw" => RAW, "sent" => text } }, first.turn.attachment)
    assert_equal first.turn.id, admit(kase, **options).turn.id
    assert_equal :submission_reused, admit(kase, **options.merge(voice_raw: "Otro dictado.")).error
    assert_equal :voice, admit(kase, voice_raw: { audio: "bytes" }).error
    assert_equal 1, kase.field_turns.count
  end

  test "opens a case only when the first dictated message is sent" do
    kase = open_case
    text = "Medí 12,4 V en XJ-2."
    opening = FieldCases::OpenText.call(account: kase.account, user: kase.user, creation_key: "opening-from-voice",
      client_submission_id: "first-submission", message: text, voice_raw: RAW)

    assert opening.created?
    assert_equal({ "voice" => { "raw" => RAW, "sent" => text } }, opening.turn.attachment)
    assert_equal text, opening.turn.message
  end

  private

  def transcribe(kase, stt:, duration_ms: "1000", audio: upload)
    FieldCases::Transcribe.call(account: kase.account, user: kase.user, field_case_id: kase.id,
      audio:, duration_ms:, stt:)
  end

  def upload(type = "audio/webm")
    file = Tempfile.new("field-clip")
    file.binmode
    file.write(AUDIO)
    file.rewind
    (@clips ||= []) << file
    ActionDispatch::Http::UploadedFile.new(tempfile: file, filename: "x.webm", type:)
  end

  teardown { @clips&.each(&:close!) }
end
