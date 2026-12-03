# frozen_string_literal: true

require "application_system_test_case"
require_relative "../support/field_case_history_helper"

class FieldCaseSpokenAnswerTest < ApplicationSystemTestCase
  include Warden::Test::Helpers
  include FieldCaseHistoryHelper

  ANSWER = "La hoja se detuvo antes de completar el cierre [1]."
  SPOKEN = "La hoja se detuvo antes de completar el cierre."

  teardown { Warden.test_reset! }

  test "the chat shows a field answer without a listen button" do
    with_shared_session(false) do
      kase = open_case
      admission = admit(kase, message: "La hoja se detiene")
      assert close_turn(kase, admission.turn, response: {
        "published_text" => SPOKEN,
        "spoken" => SPOKEN
      }).ok?
      login_as kase.user, scope: :user
      page.current_window.resize_to(430, 800)
      watch_speech(available: false)

      visit root_path(caso: kase.id)

      assert_text SPOKEN
      assert_no_button "Escuchar"
      assert_no_button "Listen"
      assert_no_text "Audio no disponible en este dispositivo."
      assert_empty page.evaluate_script("window.spokenCalls")
    end
  end

  test "only the new field answer is spoken and a reload stays quiet" do
    with_shared_session(false) do
      isolate_env("SHOW_RAG_SOURCES", "true") do
        isolate_env("HAIKU_QUERY_ANALYSIS_MODE", "off") do
          with_offline_answer do
            kase = open_case
            photo = field_photo_for(kase.account)
            admission = admit(kase, kind: "photo", field_photo_id: photo.id, message: "Foto de la guía")
            assert close_turn(kase, admission.turn, response: {
              "published_text" => "Se ve una guía.",
              "spoken" => "Se ve la guía."
            }).ok?
            login_as kase.user, scope: :user
            page.current_window.resize_to(430, 800)
            watch_speech

            visit root_path(caso: kase.id)
            assert_text "Se ve una guía."
            assert_empty page.evaluate_script("window.spokenCalls")
            find("[data-rag-chat-target='input']").set("La hoja se detiene antes de cerrar")
            find(".chat-composer-form button[type='submit']").click
            assert_answer(kase, photo, spoken: true)

            page.refresh
            assert_answer(kase, photo)
          end
        end
      end
    end
  end

  test "a completed photo turn shows the answer without a listen control" do
    with_shared_session(false) do
      with_offline_answer do
        kase = open_case
        photo = field_photo_for(kase.account)
        admission = admit(kase, kind: "photo", field_photo_id: photo.id, message: "Foto de la guía")
        login_as kase.user, scope: :user
        watch_speech(block_automatic: true)

        visit root_path(caso: kase.id)
        assert_selector ".chat-typing-dot"
        assert_empty page.evaluate_script("window.spokenCalls")

        assert close_turn(kase, admission.turn, response: {
          "published_text" => ANSWER,
          "spoken" => SPOKEN
        }).ok?

        assert_text "La hoja se detuvo", wait: 5
        assert_no_button "Escuchar"
        assert_no_text "Audio no disponible en este dispositivo."
        automatic = { "text" => SPOKEN, "lang" => "es-CL", "activated" => false }
        assert_equal [ automatic ], page.evaluate_script("window.spokenCalls")
        assert_equal [ 204 ], page.evaluate_async_script(<<~JS)
          const wait = () => window.playbackRequests.length
            ? Promise.all(window.playbackRequests)
            : new Promise((resolve) => setTimeout(() => resolve(wait()), 50))
          wait().then(arguments[0])
        JS
        events = PilotEvent.where(event: "voice_playback", correlation_id: admission.turn.correlation_id).pluck(:payload)
        assert_equal [ %w[automatic error] ], events.map { |event| event.values_at("playback_trigger", "playback_status") }
      end
    end
  end

  def after_teardown
    # End the browser session that has the speech API double installed.
    page.driver.quit
    super
  end

  private

  def assert_answer(kase, photo, spoken: false)
    assert_current_path(/caso=#{kase.id}/)
    assert_text SPOKEN.delete_suffix(".")
    assert_no_button "Escuchar"
    assert_selector("img[src='/field_photos/#{photo.id}']") do |image|
      page.evaluate_script("arguments[0].naturalWidth > 0", image)
    end
    answer = find(".chat-message", text: SPOKEN.delete_suffix("."))
    within(answer) do
      find(".chat-sources-toggle").click
      assert_text "Manual de la guía, p. 12"
    end
    calls = page.evaluate_script("window.spokenCalls").map { |call| call.values_at("text", "lang") }
    assert_equal(spoken ? [ [ SPOKEN, "es-CL" ] ] : [], calls)
  end

  def watch_speech(available: true, block_automatic: false)
    page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)
      window.spokenCalls = []
      window.playbackRequests = []
      const fetchFromBrowser = window.fetch.bind(window)
      window.fetch = (url, options) => {
        const response = fetchFromBrowser(url, options)
        if (typeof url === "string" && url.endsWith("/playback")) {
          window.playbackRequests.push(response.then(result => result.status))
        }
        return response
      }
      if (!#{available}) {
        Object.defineProperty(window, "speechSynthesis", { configurable: true, value: undefined })
        Object.defineProperty(window, "SpeechSynthesisUtterance", { configurable: true, value: undefined })
      } else {
        window.SpeechSynthesisUtterance = class { constructor(text) { this.text = text } }
        Object.defineProperty(window, "speechSynthesis", { value: {
          getVoices: () => [{ lang: "en-US", localService: true }, { lang: "es-ES", localService: false }, { lang: "es-CL", localService: true }],
          cancel: () => {},
          speak: ({ text, lang, voice, onerror, onstart, onend }) => {
            const activated = navigator.userActivation.isActive
            window.spokenCalls.push({ text, lang: voice?.lang === lang ? lang : null, activated })
            if (#{block_automatic} && !activated) queueMicrotask(() => onerror?.({ error: "not-allowed" }))
            else queueMicrotask(() => { onstart?.(); onend?.() })
          }
        } })
      }
    JS
  end

  def with_offline_answer
    preview = FieldPhotoUrlService.method(:new)
    local_photo = Object.new
    local_photo.define_singleton_method(:trusted_redirect_url?) { |url| url == "/icon.png" }
    local_photo.define_singleton_method(:call) { |_| "/icon.png" }
    FieldPhotoUrlService.define_singleton_method(:new) { |**| local_photo }
    generator = Module.new do
      define_method(:execute_rag_query) do |question, **|
        RagQueryConcern::RagResult.new(success?: true, answer: ANSWER, response_locale: :es,
          effective_question: question, generation_mode: "offline", retrieved_citations: [], doc_refs: [],
          citations: [ { number: 1, title: "Manual de la guía", page: 12 } ])
      end
    end
    RagController.prepend(generator)
    yield
  ensure
    generator&.remove_method(:execute_rag_query)
    FieldPhotoUrlService.define_singleton_method(:new, preview) if preview
  end
end
