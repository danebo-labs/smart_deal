# frozen_string_literal: true

require "application_system_test_case"
require_relative "../support/field_case_history_helper"

class FieldCaseSpokenAnswerTest < ApplicationSystemTestCase
  include Warden::Test::Helpers
  include FieldCaseHistoryHelper

  ANSWER = "La hoja se detuvo antes de completar el cierre [1]."
  SPOKEN = "La hoja se detuvo antes de completar el cierre."

  teardown { Warden.test_reset! }

  test "the listen button stays on screen when this browser cannot speak" do
    with_shared_session(false) do
      kase = open_case
      admission = admit(kase, message: "La hoja se detiene")
      published = "La hoja se detuvo antes de completar el cierre. " * 80
      assert close_turn(kase, admission.turn, response: {
        "published_text" => published,
        "spoken" => SPOKEN
      }).ok?
      login_as kase.user, scope: :user
      page.current_window.resize_to(430, 800)
      watch_speech(available: false)

      visit root_path(caso: kase.id)

      button = find_button("Escuchar")
      assert page.evaluate_script(<<~JS, button)
        (function (button) {
          var box = button.getBoundingClientRect()
          var chat = document.querySelector("[data-rag-chat-target='chatContainer']").getBoundingClientRect()
          return box.height >= 48 && box.bottom > chat.top + 8 && box.top < chat.bottom - 8
        })(arguments[0])
      JS
      assert_nil page.evaluate_script("window.speechSynthesis")
      button.click
      assert_text "Audio no disponible en este dispositivo."
      assert_empty page.evaluate_script("window.spokenCalls")
    end
  end

  test "only the new field answer is read automatically and tap still works after reloading" do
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
            assert_listen(kase, photo, automatic: true)

            page.refresh
            assert_listen(kase, photo)
          end
        end
      end
    end
  end

  test "a completed photo turn attempts speech without showing a blocked autoplay error" do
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

        button = find_button("Escuchar", wait: 5)
        automatic = { "text" => SPOKEN, "lang" => "es-CL", "activated" => false }
        assert_equal [ automatic ], page.evaluate_script("window.spokenCalls")
        assert_no_text "Audio no disponible en este dispositivo."

        button.click
        assert_equal [ automatic, automatic.merge("activated" => true) ], page.evaluate_script("window.spokenCalls")
      end
    end
  end

  def after_teardown
    # End the browser session that has the speech API double installed.
    page.driver.quit
    super
  end

  private

  def assert_listen(kase, photo, automatic: false)
    assert_current_path(/caso=#{kase.id}/)
    assert_text SPOKEN.delete_suffix(".")
    assert_selector("img[src='/field_photos/#{photo.id}']") do |image|
      page.evaluate_script("arguments[0].naturalWidth > 0", image)
    end
    answer = find(".chat-message", text: SPOKEN.delete_suffix("."))
    button = answer.find_button("Escuchar")
    within(answer) do
      find(".chat-sources-toggle").click
      assert_text "Manual de la guía, p. 12"
    end
    assert_operator page.evaluate_script("arguments[0].getBoundingClientRect().height", button), :>=, 48
    assert_operator page.evaluate_script("arguments[0].getBoundingClientRect().width", button), :>=, 144
    previous_calls = page.evaluate_script("window.spokenCalls")
    if automatic
      assert_equal [ [ SPOKEN, "es-CL" ] ], previous_calls.map { |call| call.values_at("text", "lang") }
    else
      assert_empty previous_calls
    end
    button.click
    assert_equal previous_calls + [ { "text" => SPOKEN, "lang" => "es-CL", "activated" => true } ], page.evaluate_script("window.spokenCalls")
  end

  def watch_speech(available: true, block_automatic: false)
    page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)
      window.spokenCalls = []
      if (!#{available}) {
        Object.defineProperty(window, "speechSynthesis", { configurable: true, value: undefined })
        Object.defineProperty(window, "SpeechSynthesisUtterance", { configurable: true, value: undefined })
      } else {
        window.SpeechSynthesisUtterance = class { constructor(text) { this.text = text } }
        Object.defineProperty(window, "speechSynthesis", { value: {
          getVoices: () => [{ lang: "en-US", localService: true }, { lang: "es-ES", localService: false }, { lang: "es-CL", localService: true }],
          cancel: () => {},
          speak: ({ text, lang, voice, onerror }) => {
            const activated = navigator.userActivation.isActive
            window.spokenCalls.push({ text, lang: voice?.lang === lang ? lang : null, activated })
            if (#{block_automatic} && !activated) queueMicrotask(() => onerror?.({ error: "not-allowed" }))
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
