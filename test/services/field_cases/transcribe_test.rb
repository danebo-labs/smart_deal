# frozen_string_literal: true

require "test_helper"
require_relative "../../support/field_case_history_helper"

class FieldCases::TranscribeTest < ActiveSupport::TestCase
  include FieldCaseHistoryHelper

  RAW = "  Medí 12 V en XJ-2.  "
  AUDIO = "grabación de prueba".b.freeze

  test "uses Groq with bounded case vocabulary and returns the transcript verbatim without a write" do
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
        assert_equal({ "text" => RAW }, result.payload)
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

    [ nil, "799", "30001", "1.5" ].each do |duration_ms|
      assert_equal :duration, transcribe(kase, stt: unusable_client, duration_ms:).error
    end
    assert_equal :audio, transcribe(kase, stt: unusable_client, audio: upload("text/plain")).error
    assert_equal :audio, transcribe(kase, stt: unusable_client, audio: nil).error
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
