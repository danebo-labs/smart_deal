# frozen_string_literal: true

require "test_helper"
require "open3"
require "json"

class SpokenVoiceTest < ActiveSupport::TestCase
  MODULE_PATH = Rails.root.join("app/javascript/rag/spoken_voice.js")

  test "spanish playback spells codes and keeps the question apart" do
    segments = voice("segments", text: "Cambiar el parámetro SDI-DIR queda para después. ¿Qué encontraste en el encoder?", language: "es")

    assert_equal [
      { "role" => "body", "text" => "Cambiar el parámetro ese, de, i, de, i, erre queda para después." },
      { "role" => "question", "text" => "¿Qué encontraste en el encoder?" }
    ], segments
  end

  test "spanish playback spells mixed codes and leaves ordinary capitals and accents" do
    segments = voice("segments", text: "SDI-Dir quedó en S03. P7.4 y P7.5 siguen. LED 3 DOWN significa la dirección leída.", language: "es")

    assert_equal [
      { "role" => "body", "text" => "ese, de, i, de, i, erre quedó en ese, cero, tres. pe, siete, punto, cuatro y pe, siete, punto, cinco siguen. ele, e, de 3 DOWN significa la dirección leída." }
    ], segments
  end

  test "spanish playback spells LRD, DOS and a leading zero without changing a plain sentence" do
    codes = voice("segments", text: "La fotocélula LRD estaba activa. El código 0102 no volvió. DOS sigue. ¿Sigue la dirección?", language: "es")
    plain = voice("segments", text: "La dirección y el niño siguen iguales.", language: "es")
    zero = voice("segments", text: "en 0", language: "es")
    missing = voice("segments", text: "Qué encontraste?", language: "es")

    assert_equal "La fotocélula ele, erre, de estaba activa. El código cero, uno, cero, dos no volvió. de, o, ese sigue.", codes[0]["text"]
    assert_equal "¿Sigue la dirección?", codes[1]["text"]
    assert_equal [ { "role" => "body", "text" => "La dirección y el niño siguen iguales." } ], plain
    assert_equal [ { "role" => "body", "text" => "en 0" } ], zero
    assert_equal [ { "role" => "question", "text" => "¿Qué encontraste?" } ], missing
  end

  test "a spanish answer prefers a chilean voice and never an english one" do
    voices = [
      { "voiceURI" => "en", "name" => "Samantha", "lang" => "en-US", "localService" => true },
      { "voiceURI" => "es-es", "name" => "Mujer", "lang" => "es-ES", "localService" => true },
      { "voiceURI" => "es-cl", "name" => "Hombre", "lang" => "es-CL", "localService" => false }
    ]

    chosen = voice("resolve", voices: voices, language: "es")
    saved = voice("resolve", voices: voices, language: "es", choice: { "voiceURI" => "es-es", "name" => "Mujer", "lang" => "es-ES" })
    missing = voice("resolve", voices: voices, language: "es", choice: { "voiceURI" => "gone", "name" => "Ida", "lang" => "es-ES" })
    english_only = voice("resolve", voices: [ voices[0] ], language: "es")

    assert_equal "es-cl", chosen["voice"]["voiceURI"]
    assert_equal false, chosen["fallback"]
    assert_equal "es-es", saved["voice"]["voiceURI"]
    assert_equal false, saved["fallback"]
    assert_equal "es-cl", missing["voice"]["voiceURI"]
    assert_equal true, missing["fallback"]
    assert_nil english_only["voice"]
    assert_equal false, voice("matches", voice: voices[0], language: "es")
    assert_equal true, voice("matches", voice: voices[2], language: "es")
  end

  test "an explicit voice choice is stored without treating the preview as a choice" do
    stored = voice("remember", voice: { "voiceURI" => "es-cl", "name" => "Chile", "lang" => "es-CL" })

    assert_equal({ "voiceURI" => "es-cl", "name" => "Chile", "lang" => "es-CL" }, stored)
  end

  private

  def voice(operation, **payload)
    program = <<~JS
      import { matchesLanguage, playbackSegments, readVoiceChoice, resolveVoice, writeVoiceChoice } from #{JSON.generate("file://#{MODULE_PATH}")}
      const request = JSON.parse(process.env.VOICE_REQUEST)
      const storage = {
        data: new Map(),
        getItem(key) { return this.data.has(key) ? this.data.get(key) : null },
        setItem(key, value) { this.data.set(key, value) }
      }
      let result
      if (request.operation === "segments") result = playbackSegments(request.text, request.language)
      else if (request.operation === "resolve") result = resolveVoice(request.voices, request.language, request.choice || null)
      else if (request.operation === "matches") result = matchesLanguage(request.voice, request.language)
      else if (request.operation === "remember") {
        writeVoiceChoice(storage, request.voice)
        result = readVoiceChoice(storage)
      }
      console.log(JSON.stringify(result))
    JS
    stdout, stderr, status = Open3.capture3(
      { "VOICE_REQUEST" => { operation: operation, **payload }.to_json },
      "node", "--input-type=module", "-e", program
    )
    assert status.success?, stderr
    JSON.parse(stdout)
  end
end
