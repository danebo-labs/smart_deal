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

  test "a label is spelled the first time and said short when it comes again" do
    segments = voice("segments", language: "es",
      text: "Usted reporta 77U y 77N activas a la vez. Si 77U sigue activa, el bloqueo sigue. ¿77U y 77N siguen encendidas?")

    assert_equal [
      { "role" => "body", "text" => "Usted reporta siete, siete, u y siete, siete, ene activas a la vez. Si 77 u sigue activa, el bloqueo sigue." },
      { "role" => "question", "text" => "¿77 u y 77 ene siguen encendidas?" }
    ], segments
  end

  test "a label already spelled in the case is said short, keeping a leading zero and a decimal point" do
    segments = voice("segments", language: "es", heard: %w[77U S03 P7.4 0102 LRD],
      text: "Con 77U activa, S03 vuelve. P7.4 y 0102 siguen. LRD también, y 77N no.")

    assert_equal [
      { "role" => "body", "text" => "Con 77 u activa, ese cero tres vuelve. pe 7 punto 4 y cero uno cero dos siguen. ele erre de también, y siete, siete, ene no." }
    ], segments
  end

  # Pilot feedback 2026-12-12: hearing «V3F16L» spelled back is tiring. The
  # technician dictated it, so the answer that opens the case says it short.
  test "the labels the technician dictated are said short from the first answer" do
    dictated = voice("labels", language: "es",
      text: "Estoy con un KONE Monospace con V3F16L. Mido 24 VDC en el borne AX1 y veo la falla 0102, el LED DOWN encendido.")
    segments = voice("segments", language: "es", heard: dictated,
      text: "El V3F16L de KONE muestra la falla 0102. Revise AX1 y después BX2 con el LED y la LRD.")

    assert_equal %w[KONE V3F16L AX1 0102 LED], dictated
    assert_equal [
      { "role" => "body", "text" => "El uve 3 efe 16 ele de Kone muestra la falla cero uno cero dos. " \
        "Revise a equis 1 y después be, equis, dos con el Led y la ele, erre, de." }
    ], segments
  end

  test "a long label that mixes letters and digits is one label, spelled once" do
    segments = voice("segments", language: "es", text: "El variador V3F16L usa la placa LCE230. El V3F16L sigue.")

    assert_equal [
      { "role" => "body", "text" => "El variador uve, tres, efe, uno, seis, ele usa la placa ele, ce, e, dos, tres, cero. El uve 3 efe 16 ele sigue." }
    ], segments
  end

  test "a measure is heard as a quantity and never spelled as a code" do
    spanish = voice("segments", language: "es",
      text: "La lectura fue 23,8 Vcc en AX1 y 24V en BX2. Debe haber 24 VDC, 380 VAC, 50 Hz, 1 V y 4 kΩ. ¿Mide 24 V?")
    plain = voice("segments", language: "es", text: "El piso 3 A queda a 5 m del borne W. Espere 30 s a 40 °C.")
    english = voice("segments", language: "en", text: "It reads 24 VDC at 50 Hz.")

    assert_equal "La lectura fue 23,8 voltios de corriente continua en a, equis, uno y 24 voltios en be, equis, dos. " \
      "Debe haber 24 voltios de corriente continua, 380 voltios de corriente alterna, 50 hercios, 1 voltio y 4 kiloohmios.", spanish[0]["text"]
    assert_equal "¿Mide 24 voltios?", spanish[1]["text"]
    assert_equal "El piso 3 A queda a 5 metros del borne W. Espere 30 segundos a 40 grados Celsius.", plain[0]["text"]
    assert_equal "It reads 24 volts direct current at 50 hertz.", english[0]["text"]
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
      import { matchesLanguage, playbackSegments, readVoiceChoice, resolveVoice, spokenLabels, writeVoiceChoice } from #{JSON.generate("file://#{MODULE_PATH}")}
      const request = JSON.parse(process.env.VOICE_REQUEST)
      const storage = {
        data: new Map(),
        getItem(key) { return this.data.has(key) ? this.data.get(key) : null },
        setItem(key, value) { this.data.set(key, value) }
      }
      let result
      if (request.operation === "segments") result = playbackSegments(request.text, request.language, request.heard ? new Set(request.heard) : null)
      else if (request.operation === "labels") result = spokenLabels(request.text, request.language)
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
