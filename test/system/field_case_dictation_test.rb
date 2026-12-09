# frozen_string_literal: true

require "application_system_test_case"
require_relative "../support/field_case_history_helper"
require_relative "../support/field_dictation_stt_helper"

class FieldCaseDictationTest < ApplicationSystemTestCase
  include Warden::Test::Helpers
  include FieldCaseHistoryHelper
  include FieldDictationSttHelper

  driven_by :selenium, using: :headless_chrome, screen_size: [ 390, 844 ],
            options: { name: :selenium_field_mic } do |options|
    options.add_argument("--use-fake-ui-for-media-stream")
    options.add_argument("--use-fake-device-for-media-stream")
  end

  INPUT = "[data-rag-chat-target='input']"
  VOICE = "[data-rag-chat-target='voiceButton']"
  STATUS = "[data-rag-chat-target='voiceStatus']"
  RAW = "Medí 12 V en XJ-2."
  EDITED = "Medí 12,4 V en XJ-2."
  TYPED = "Repetí la medición."
  ANSWER = "Registré el resultado de la medición."

  teardown { Warden.test_reset! }

  test "edits a dictated draft before sending through the regular composer, then sends typed text" do
    with_shared_session(false) do
      with_offline_answer do
        kase = open_case
        visit_chat(kase)

        with_transcript(RAW) do
          assert_operator evaluate_script("document.querySelector(arguments[0]).getBoundingClientRect().height", VOICE), :>=, 48
          record_clip

          assert_selector INPUT do |element|
            element.value == RAW
          end
          assert_selector "[data-rag-chat-target='voiceHighlights'] mark", text: "12 V"
          assert_selector "[data-rag-chat-target='voiceHighlights'] mark", text: "XJ-2"
          assert_selector "[aria-label='Descartar transcripción']"
          assert_no_button "Leer borrador"
          assert_no_text "Revisa el dictado"
          assert_empty kase.field_turns
          find(INPUT).set("Texto que debe desaparecer")
          record_clip
          assert_equal RAW, find(INPUT).value

          find(INPUT).set(EDITED)

          send_text(EDITED)
          turn = kase.field_turns.sole
          assert_equal EDITED, turn.message
          dictated = turn.attachment.fetch("voice")
          assert_equal [ RAW, EDITED ], dictated.values_at("raw", "sent")
          event = PilotEvent.where(event: "voice_transcription", correlation_id: dictated.fetch("dictation_ids")).sole
          assert_equal [ kase.account_id, kase.user_id, kase.id ], [ event.account_id, event.user_id, event.payload["field_case_id"] ]
          assert_no_button "Leer borrador"

          send_text(TYPED)
          turns = kase.field_turns.order(:sequence).to_a
          assert_equal [ EDITED, TYPED ], turns.map(&:message)
          assert_empty turns.last.attachment
        end
      end
    end
  end

  test "desktop dictation stays open until the technician stops it" do
    with_shared_session(false) do
      visit_chat
      page.current_window.resize_to(1280, 800)
      with_transcript(RAW) do
        click_button "Dictar"
        assert_selector "#{VOICE}[data-state='recording']"
        assert_selector "[data-rag-chat-target='voiceTimer']:not([hidden])", text: /\d+:\d{2}/
        assert_selector STATUS, text: /Grabando/
        sleep 1.6
        assert_selector "#{VOICE}[data-state='recording']"
        assert_selector "[data-rag-chat-target='voiceDraftSlot']:not([hidden])"
        assert_selector STATUS, text: /Grabando \d+:\d{2}/
        click_button "Detener dictado"
        assert_selector INPUT do |element|
          element.value == RAW
        end
      end
    end
  ensure
    page.current_window.resize_to(390, 844)
  end

  test "an empty transcript leaves the composer and the case untouched" do
    with_shared_session(false) do
      visit_chat
      find(INPUT).set("Texto previo")
      with_transcript("  ") do
        assert_no_difference([ "FieldCase.count", "FieldTurn.count" ]) do
          record_clip
          assert_selector STATUS, text: "No te escuché"
        end
        assert_equal "Texto previo", find(INPUT).value
        assert_no_button "Leer borrador"
      end
    end
  end

  test "retries the same locally held clip once after a network error and returns to typing" do
    with_shared_session(false) do
      with_offline_answer do
        kase = open_case
        visit_chat(kase)
        execute_script(<<~JS)
          const originalFetch = window.fetch.bind(window)
          window.dictationUploads = []
          window.fetch = (url, options) => {
            if (url === "/field_cases/transcribe") {
              window.dictationUploads.push(options.body.get("audio").size)
              return Promise.reject(new TypeError("Failed to fetch"))
            }

            return originalFetch(url, options)
          }
        JS

        record_clip
        assert_selector STATUS, text: "Falló la conexión"
        click_button "Reintentar dictado"
        assert_selector STATUS, text: "Falló el dictado. Puedes escribir."
        assert_no_button "Reintentar dictado"
        assert_button "Dictar"
        uploads = evaluate_script("window.dictationUploads")
        assert_equal 2, uploads.size
        assert_operator uploads.first, :>, 0
        assert_equal uploads.first, uploads.last
        assert_empty kase.field_turns

        send_text(TYPED)
        assert_equal TYPED, kase.field_turns.sole.message
        assert_empty kase.field_turns.sole.attachment
      end
    end
  end

  private

  def visit_chat(kase = nil)
    login_as users(:one), scope: :user
    visit kase ? root_path(caso: kase.id) : root_path
    click_button "＋ Nuevo caso" unless kase
    page.driver.browser.execute_cdp(
      "Browser.grantPermissions",
      origin: evaluate_script("window.location.origin"),
      permissions: [ "audioCapture" ]
    )
    assert_selector "#{VOICE}[data-state='idle']:enabled"
    assert_selector "[data-rag-chat-target='caseTitle']", text: "Caso #{kase.id}" if kase
  end

  def record_clip
    click_button "Dictar"
    assert_selector "#{VOICE}[data-state='recording']"
    assert_selector "[data-rag-chat-target='voiceTimer']", text: /\d+:\d{2}/
    assert_selector STATUS, text: /Grabando/
    sleep 1.6
    assert_selector "#{VOICE}[data-state='recording']"
    assert_selector STATUS, text: /Grabando/
    click_button "Detener dictado"
    assert_selector "#{VOICE}[data-state='idle'], #{VOICE}[data-state='retry']", wait: 10
  end

  def send_text(text)
    find(INPUT).set(text)
    find("[data-rag-chat-target='sendButton']:enabled").click
    assert_text text
    assert_selector "#{VOICE}:enabled"
    assert_text ANSWER
  end

  def with_transcript(text, &block)
    stt = Object.new
    stt.define_singleton_method(:transcribe_audio) do |**request|
      SpeechToText::Result.new(text: text, duration_seconds: request.fetch(:duration_hint_seconds), provider: "groq",
        model: "whisper-large-v3-turbo", raw: {})
    end

    with_field_stt(stt, &block)
  end

  def with_offline_answer
    generator = Module.new do
      define_method(:execute_rag_query) do |question, **|
        RagQueryConcern::RagResult.new(success?: true, answer: ANSWER, response_locale: :es,
          effective_question: question, generation_mode: "offline", retrieved_citations: [], doc_refs: [], citations: [])
      end
    end
    RagController.prepend(generator)
    isolate_env("HAIKU_QUERY_ANALYSIS_MODE", "off") { yield }
  ensure
    generator&.remove_method(:execute_rag_query)
  end
end
