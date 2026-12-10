# frozen_string_literal: true

require "application_system_test_case"
require_relative "../support/opening_chat_double"

class OpeningChatTest < ApplicationSystemTestCase
  setup do
    OpeningChatDouble.install!
    OpeningChatDouble.answer = "Respuesta:"
  end

  teardown do
    OpeningChatDouble.answer = nil
    ENV.delete("FIELD_CASE_HISTORY_ENABLED")
    FieldTurn.delete_all
    FieldCase.delete_all
  end

  test "login opens an empty chat and the first two texts stay in one case" do
    ENV.delete("FIELD_CASE_HISTORY_ENABLED")
    sign_in_through_the_form

    assert_selector "[data-rag-chat-target='input']:not([disabled])"
    assert_no_selector "[data-rag-chat-target='messages'] .chat-message"
    assert_no_selector "[data-selected='true']"
    assert_equal 0, FieldCase.count

    click_button "＋ Nuevo caso"
    assert_equal 0, FieldCase.count
    visit root_path
    assert_equal 0, FieldCase.count
    assert_field_ready

    find("[data-rag-chat-target='input']").set("primer aviso")
    page.execute_script(<<~JS)
      const form = document.querySelector("form.chat-composer-form")
      form.requestSubmit()
      form.requestSubmit()
    JS
    assert_text "Respuesta: primer aviso"
    assert_field_ready
    assert_current_path(/caso=\d+/)
    assert_equal 1, FieldCase.count
    assert_equal 1, FieldTurn.count

    find("[data-rag-chat-target='input']").set("segundo aviso")
    find("[data-rag-chat-target='sendButton']").click
    assert_text "Respuesta: segundo aviso"
    case_id = FieldCase.pick(:id)
    assert_equal [ "primer aviso", "segundo aviso" ], FieldTurn.order(:sequence).pluck(:message)
    assert_equal 1, FieldCase.count

    visit current_url
    assert_text "primer aviso"
    assert_text "Respuesta: primer aviso"
    assert_text "segundo aviso"
    assert_text "Respuesta: segundo aviso"
    assert_current_path(/caso=#{case_id}/)

    find("summary", text: "Historial").click
    click_button "Caso #{case_id}"
    assert_text "primer aviso"
    assert_text "segundo aviso"
    assert_current_path(/caso=#{case_id}/)

    click_button "＋ Nuevo caso"
    assert_no_selector "[data-rag-chat-target='messages'] .chat-message"
    assert_field_ready
    assert_no_current_path(/caso=/)
    assert_equal 1, FieldCase.count
    assert_equal 2, FieldTurn.count
  end

  test "the empty chat selects a manual without asking for a new case" do
    ENV["FIELD_CASE_HISTORY_ENABLED"] = "false"
    sign_in_through_the_form
    page.execute_script(<<~JS)
      const host = document.querySelector("[data-rag-chat-target='caseNotice']").parentElement
      const button = document.createElement("button")
      button.type = "button"
      button.dataset.docId = "4242"
      button.dataset.selected = "false"
      button.dataset.action = "click->rag-chat#toggleDocSelection"
      button.textContent = "Manual Thyssen"
      host.appendChild(button)
    JS

    click_button "Manual Thyssen"
    assert_selector "[data-doc-id='4242'][data-selected='true']"
    assert_no_text "Abre un caso para fijar manuales."
    assert_equal 0, FieldCase.count

    click_button "＋ Nuevo caso"
    assert_selector "[data-doc-id='4242'][data-selected='false']"
    click_button "Manual Thyssen"
    assert_selector "[data-doc-id='4242'][data-selected='true']"
    assert_no_text "Abre un caso para fijar manuales."
    assert_equal 0, FieldCase.count
  end

  test "a failed first send keeps the draft and the retry creates one case" do
    ENV["FIELD_CASE_HISTORY_ENABLED"] = "false"
    sign_in_through_the_form
    page.execute_script(<<~JS)
      window.__originalFetch = window.fetch
      window.fetch = (url, options) => {
        if (String(url).includes("/rag/ask")) {
          return Promise.resolve(new Response(JSON.stringify({ error: "down" }), {
            status: 500,
            headers: { "Content-Type": "application/json" }
          }))
        }
        return window.__originalFetch(url, options)
      }
    JS

    find("[data-rag-chat-target='input']").set("borrador que queda")
    find("[data-rag-chat-target='sendButton']").click
    assert_selector "[data-rag-chat-target='caseNotice']", text: /\S/
    assert_selector "[data-rag-chat-target='sendButton']:not([disabled])"
    assert_no_text "Respuesta:"
    assert_equal "borrador que queda", find("[data-rag-chat-target='input']").value
    assert_equal 0, FieldCase.count
    assert_equal 0, FieldTurn.count

    page.execute_script("window.fetch = window.__originalFetch")
    find("[data-rag-chat-target='sendButton']").click
    assert_text "Respuesta: borrador que queda"
    assert_equal 1, FieldCase.count
    assert_equal 1, FieldTurn.count
    assert_equal [ "borrador que queda" ], FieldTurn.order(:sequence).pluck(:message)
  end

  test "mobile shows the first wait indicator and returns to the case list" do
    page.current_window.resize_to(390, 844)
    sign_in_through_the_form
    click_button "＋ Nuevo caso"
    assert_selector "[role='tab']", text: "Fuentes"

    page.execute_script(<<~JS)
      const actualFetch = window.fetch
      window.fetch = (url, options) => {
        if (url === "/rag/ask") {
          return new Promise(resolve => {
            window.releaseFirstSend = () => resolve(actualFetch(url, options))
          })
        }
        return actualFetch(url, options)
      }
    JS
    find("[data-rag-chat-target='input']").set("primer aviso móvil")
    find("[data-rag-chat-target='sendButton']").click
    assert_selector ".chat-typing-dot", count: 3
    assert_equal 0, FieldCase.count

    page.execute_script("window.releaseFirstSend()")
    assert_selector ".chat-message-assistant", text: "primer aviso móvil"
    assert_no_selector ".chat-typing-dot"
    assert_selector "button.answer-listen", text: /Escuchar|Detener/
    boxes = page.evaluate_script(<<~JS)
      (() => {
        const box = (selector) => {
          const node = document.querySelector(selector)
          const rect = node.getBoundingClientRect()
          return { left: rect.left, right: rect.right, width: rect.width }
        }
        return { user: box(".chat-message-user"), assistant: box(".chat-message-assistant") }
      })()
    JS
    assert_operator boxes["user"]["left"], :>, boxes["assistant"]["left"]
    assert_operator boxes["user"]["width"], :<, boxes["assistant"]["width"]
    assert_in_delta boxes["assistant"]["right"], boxes["user"]["right"], 2
    assert_equal 1, FieldCase.count

    click_button "Volver a los casos"
    assert_selector "[data-rag-chat-target='mobileCases']", text: "Casos"
    assert_selector "[data-rag-chat-target='mobileCaseList'] button"
    assert_no_selector "[data-rag-chat-target='input']"
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "a 502 after saving recovers the first and following answers without another post" do
    sign_in_through_the_form
    assert_field_ready
    page.execute_script(<<~JS)
      const actualFetch = window.fetch
      window.turnPosts = 0
      window.recoveryReads = 0
      window.fetch = async (url, options) => {
        if (url.startsWith("/field_cases/submission?") && ++window.recoveryReads === 1) {
          return new Response(null, { status: 404 })
        }

        const response = await actualFetch(url, options)
        if (url !== "/rag/ask") return response

        window.turnPosts++
        if (!response.ok) return response

        return new Response("<h1>Bad Gateway</h1>", { status: 502 })
      }
    JS

    [ "BL6 Er2", "Apareció en el piso 3" ].each do |message|
      find("[data-rag-chat-target='input']").set(message)
      find("[data-rag-chat-target='sendButton']").click
      assert_selector ".chat-message-assistant", text: "Respuesta: #{message}", wait: 10
      assert_field_ready
    end
    assert_no_text "No se pudo enviar"
    assert_equal 2, page.evaluate_script("window.turnPosts")
    assert_equal 3, page.evaluate_script("window.recoveryReads")
    assert_equal 2, OpeningChatDouble.calls
    assert_equal 1, FieldCase.count
    assert_equal [ "BL6 Er2", "Apareció en el piso 3" ], FieldTurn.order(:sequence).pluck(:message)
  end

  test "an unconfirmed 502 keeps the draft and reuses the submission id on manual retry" do
    sign_in_through_the_form
    assert_field_ready
    page.execute_script(<<~JS)
      const actualFetch = window.fetch
      window.submissionIds = []
      window.fetch = (url, options) => {
        if (url === "/rag/ask") {
          window.submissionIds.push(JSON.parse(options.body).client_submission_id)
          if (window.submissionIds.length === 1) {
            return Promise.resolve(new Response(null, { status: 502 }))
          }
        }
        return actualFetch(url, options)
      }
    JS

    message = "BL6 Er2"
    find("[data-rag-chat-target='input']").set(message)
    find("[data-rag-chat-target='sendButton']").click
    assert_text "No pudimos confirmar el envío.", wait: 10
    assert_equal message, find("[data-rag-chat-target='input']").value
    assert_equal 0, FieldTurn.count

    find("[data-rag-chat-target='sendButton']").click
    assert_selector ".chat-message-assistant", text: "Respuesta: #{message}"
    ids = page.evaluate_script("window.submissionIds")
    assert_equal 2, ids.size
    assert_equal ids.first, ids.last
    assert_equal 1, FieldTurn.count
  end

  test "history rows use a report icon, the activity time, and alternating colors" do
    sign_in_through_the_form
    send_case_message("puerta del piso")
    first = FieldCase.order(:id).last
    send_case_message("motor en falla")
    second = FieldCase.order(:id).last
    first.update!(title: "Puerta", last_activity_at: Time.zone.local(2026, 12, 4, 14, 41))
    second.update!(title: "Motor", last_activity_at: Time.zone.local(2026, 12, 4, 15, 2))

    visit root_path
    find("summary", text: "Historial").click
    assert_history_rows("[data-rag-chat-target='caseList']")

    page.current_window.resize_to(390, 844)
    visit root_path
    assert_selector "[data-rag-chat-target='mobileCases']", text: "Casos"
    assert_history_rows("[data-rag-chat-target='mobileCaseList']")
  end

  test "history stays on when the env is absent" do
    ENV.delete("FIELD_CASE_HISTORY_ENABLED")
    sign_in_through_the_form

    assert_button "＋ Nuevo caso"
    find("[data-rag-chat-target='input']").set("aviso suelto")
    find("[data-rag-chat-target='sendButton']").click
    assert_text "Respuesta: aviso suelto"
    assert_equal 1, FieldCase.count
    assert_equal [ "aviso suelto" ], FieldTurn.order(:sequence).pluck(:message)
    assert_current_path(/caso=/)
  end

  private

  def send_case_message(text)
    click_button "＋ Nuevo caso"
    find("[data-rag-chat-target='input']").set(text)
    find("[data-rag-chat-target='sendButton']").click
    assert_text "Respuesta: #{text}"
  end

  def assert_history_rows(list)
    rows = all("#{list} > div", minimum: 2)
    assert_includes rows[0][:class], "bg-white"
    assert_includes rows[1][:class], "bg-[hsl(217,91%,97%)]"
    assert_equal "Motor", rows[0].find("span").text
    assert_equal "04-12-2026 15:02", rows[0].find("time").text
    assert_equal "Puerta", rows[1].find("span").text
    assert_equal "04-12-2026 14:41", rows[1].find("time").text
    assert_selector "#{list} a[aria-label='Informe del caso'] svg", count: 2
    assert_no_selector "#{list} a", text: "Informe"
  end

  def sign_in_through_the_form
    visit new_user_session_path
    fill_in "user_email", with: users(:one).email
    fill_in "user_password", with: "password123"
    find("input[type=submit]").click
    assert_selector "[data-rag-chat-target='input'], [data-rag-chat-target='mobileCases']"
  end

  def assert_field_ready
    assert_selector "[data-rag-chat-target='input']:not([disabled])"
    assert_equal "", find("[data-rag-chat-target='input']").value
    page.document.synchronize do
      ready = page.evaluate_script(<<~JS)
        (() => {
          const el = document.querySelector("[data-controller~='rag-chat']")
          return !!(window.Stimulus && el && window.Stimulus.getControllerForElementAndIdentifier(el, "rag-chat"))
        })()
      JS
      raise Capybara::ElementNotFound, "rag-chat controller" unless ready
    end
  end
end
