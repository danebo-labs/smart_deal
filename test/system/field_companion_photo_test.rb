# frozen_string_literal: true

require "application_system_test_case"

# CG-D19: a photo with a question is one visible answer. The chat never draws
# a vision card, a "searching the manuals" placeholder, or a redraw.
class FieldCompanionPhotoTest < ApplicationSystemTestCase
  include Warden::Test::Helpers

  setup do
    login_as users(:one), scope: :user
    visit root_path
    click_button "＋ Nuevo caso"
    assert_selector "[data-rag-chat-target='input']"
  end

  teardown do
    Warden.test_reset!
  end

  test "photo and question use one visible answer bubble on mobile" do
    page.driver.browser.execute_cdp(
      "Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true
    )
    before = all(".chat-row-assistant", visible: :all).size

    invoke_chat_controller(
      "addPhotoQuestionAnswer",
      status: "photo_question_answered",
      correlation_id: "photo:cg-d19",
      answer: "Por la foto, esto parece el conjunto de fijación de los cables. El manual recuperado no trae la cota.",
      citations: [],
      field_photo_id: 42,
      thumbnail_url: "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw==",
      response_locale: "es"
    )

    assert_selector ".chat-row-assistant", count: before + 1, visible: :all
    within(all(".chat-row-assistant", visible: :all).last) do
      assert_text "Por la foto, esto parece el conjunto de fijación de los cables."
      assert_no_text "Buscando tu pregunta en los manuales"
      assert_button "Preguntar sobre esta foto"
      assert_selector "img"
      assert_no_selector "[data-photo-answer]"
    end

    capture = ENV["FIELD_COMPANION_PHOTO_CAPTURE"]
    page.save_screenshot(capture) if capture.present?
  end

  test "a failed answer shows the paid visual reading in the same bubble" do
    before = all(".chat-row-assistant", visible: :all).size
    invoke_chat_controller(
      "addPhotoQuestionAnswer",
      correlation_id: "photo:failed",
      visual_summary: "Se ve una placa con un indicador rojo.",
      answer: "No pude consultar los manuales.", citations: [], field_photo_id: 42, response_locale: "es"
    )

    assert_selector ".chat-row-assistant", count: before + 1, visible: :all
    within(all(".chat-row-assistant", visible: :all).last) do
      assert_text "Se ve una placa con un indicador rojo."
      assert_text "No pude consultar los manuales."
      assert_selector "[data-photo-visual-summary]"
      assert_button "Preguntar sobre esta foto"
    end
  end

  test "the mobile transcription card keeps the photo attachment" do
    page.driver.browser.execute_cdp(
      "Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true
    )

    evaluate_script(<<~JAVASCRIPT)
      (function () {
        const element = document.querySelector('[data-controller~="rag-chat"]')
        const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "rag-chat")
        controller.showVoiceDraft({ editing: true })
      })()
    JAVASCRIPT

    assert_selector "[data-rag-chat-target='voiceDraftSlot']:not([hidden]) [data-voice-draft-controls] [aria-label='Adjuntar archivo']"

    evaluate_script(<<~JAVASCRIPT)
      (function () {
        const element = document.querySelector('[data-controller~="rag-chat"]')
        const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "rag-chat")
        controller.showVoiceDraft(false)
      })()
    JAVASCRIPT

    assert_selector "[data-rag-chat-target='composerRow']:not([hidden]) [aria-label='Adjuntar archivo']"
  end

  test "a pending photo and a sent photo open in the viewer" do
    page.driver.browser.execute_cdp(
      "Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true
    )
    evaluate_script(<<~JAVASCRIPT)
      (function () {
        const element = document.querySelector('[data-controller~="rag-chat"]')
        const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "rag-chat")
        controller.showVoiceDraft({ editing: true })
      })()
    JAVASCRIPT

    photo = Rails.root.join("test/fixtures/files/field_companion/otis_case29/otis-t1-console.jpg")
    find("[data-rag-chat-target='fileInput']", visible: :all).set(photo.to_s)

    within "[data-rag-chat-target='voiceDraftSlot'] [data-rag-chat-target='imageThumbButton']" do
      find("[data-rag-chat-target='fileName']", text: "otis-t1-console.jpg").click
    end
    assert_selector "#image-lightbox-overlay:not(.hidden) [data-lightbox-img][data-loaded='true']"
    assert_match(/\Ablob:/, find("#image-lightbox-overlay [data-lightbox-img]")[:src])
    find("#image-lightbox-overlay [data-lightbox-close]").click
    assert_selector "#image-lightbox-overlay.hidden", visible: :all
    assert_selector "[data-rag-chat-target='voiceDraftSlot']:not([hidden]) [data-rag-chat-target='imageThumbButton']"

    evaluate_script(<<~JAVASCRIPT)
      (function () {
        const element = document.querySelector('[data-controller~="rag-chat"]')
        const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "rag-chat")
        controller.showVoiceDraft(false)
        controller.addImageMessage("/field_photos/42", "Foto de la guía")
      })()
    JAVASCRIPT

    find(".chat-row-user button[data-image-url='/field_photos/42']").click
    assert_selector "#image-lightbox-overlay:not(.hidden)"
    assert_match(%r{/field_photos/42\z}, evaluate_script("document.querySelector('#image-lightbox-overlay [data-lightbox-img]').src"))
    find("#image-lightbox-overlay [data-lightbox-close]").click
    assert_selector "#image-lightbox-overlay.hidden", visible: :all
    assert_text "Foto de la guía"

    invoke_chat_controller(
      "addPhotoQuestionAnswer",
      answer: "La guía se ve en la foto.", citations: [], field_photo_id: 42,
      thumbnail_url: "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw==",
      response_locale: "es"
    )
    within(all(".chat-row-assistant", visible: :all).last) do
      find("button[data-image-url='/field_photos/42']").click
    end
    assert_selector "#image-lightbox-overlay:not(.hidden)"
    assert_equal "/field_photos/42", evaluate_script("document.getElementById('image-lightbox-overlay')._currentSrc")
    find("#image-lightbox-overlay [data-lightbox-close]").click
    assert_selector "#image-lightbox-overlay.hidden", visible: :all
    assert_text "La guía se ve en la foto."
  end

  test "closing an enlarged pending photo preserves the first message draft" do
    message = "Estoy con un BL6 y veo Er2."
    find("[data-rag-chat-target='input']").set(message)
    photo = Rails.root.join("test/fixtures/files/field_companion/otis_case29/otis-t1-console.jpg")
    find("[data-rag-chat-target='fileInput']", visible: :all).set(photo.to_s)
    history_length = evaluate_script("history.length")

    find("[data-rag-chat-target='imageThumbButton']").click
    assert_selector "#image-lightbox-overlay:not(.hidden) [data-lightbox-img][data-loaded='true']"
    find("#image-lightbox-overlay [data-lightbox-close]").click
    assert_selector "#image-lightbox-overlay.hidden", visible: :all

    assert_equal history_length, evaluate_script("history.length")
    assert_equal message, find("[data-rag-chat-target='input']").value
    assert_selector "[data-rag-chat-target='fileName']", text: "otis-t1-console.jpg"
    assert_no_text message, exact: true
  end

  test "a photo alone shows the reading in prose without metadata" do
    before = all(".chat-row-assistant", visible: :all).size
    invoke_chat_controller(
      "addImageSummaryMessage",
      status: "photo_analyzed",
      correlation_id: "photo:alone",
      canonical_name: "UNKNOWN",
      aliases: [ "Hidden alias" ],
      summary: "Veo un amarre de cables con resortes.",
      field_photo_id: 42,
      response_locale: "es"
    )

    assert_selector ".chat-row-assistant", count: before + 1, visible: :all
    within(all(".chat-row-assistant", visible: :all).last) do
      assert_text "Veo un amarre de cables con resortes."
      assert_no_text "UNKNOWN"
      assert_no_text "Hidden alias"
      assert_button "Preguntar sobre esta foto"
    end
  end

  private

  def invoke_chat_controller(method, payload)
    result = evaluate_script(<<~JAVASCRIPT, method, payload.to_json)
      (function (methodName, payloadJson) {
        const element = document.querySelector('[data-controller~="rag-chat"]')
        const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "rag-chat")
        controller[methodName](JSON.parse(payloadJson))
        return true
      })(arguments[0], arguments[1])
    JAVASCRIPT
    assert_equal true, result
  end
end
