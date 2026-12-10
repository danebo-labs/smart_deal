# frozen_string_literal: true

require "test_helper"
require "base64"
require "pdf-reader"
require "stringio"
require_relative "../support/field_case_history_helper"

class FieldCasesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include FieldCaseHistoryHelper

  setup do
    enable_history!
    @user = users(:one)
    @account = accounts(:legacy)
  end

  teardown { disable_history! }

  test "redirects an unauthenticated visitor" do
    get field_cases_path
    assert_response :redirect
  end

  test "index, show and create respond 404 for a shared session" do
    sign_in @user
    kase = open_case

    with_shared_session(true) do
      get field_cases_path
      assert_response :not_found

      get field_case_path(kase)
      assert_response :not_found

      assert_no_difference("FieldCase.count") do
        post field_cases_path, params: { creation_key: SecureRandom.uuid }, as: :json
      end
      assert_response :not_found
    end
  end

  test "index stays open when the env is absent or false" do
    sign_in @user
    open_case

    [ nil, "false" ].each do |value|
      isolate_env("FIELD_CASE_HISTORY_ENABLED", value) do
        get field_cases_path
        assert_response :success
      end
    end
  end

  test "create starts without pins and a repeated key returns the same case" do
    sign_in @user
    key = SecureRandom.uuid

    post field_cases_path, params: { creation_key: key }, as: :json
    assert_response :created
    assert_equal "private, no-store", response.headers["Cache-Control"]
    body = response.parsed_body
    assert_equal [], body["document_focus"]
    assert_equal "resumable", body["mode"]
    assert_equal 0, body["state_revision"]
    assert_nil body["title"]
    assert_match(/\Aep_[0-9a-f]{16}\z/, body["episode_id"])

    post field_cases_path, params: { creation_key: key }, as: :json
    assert_response :ok
    assert_equal body["id"], response.parsed_body["id"]
    assert_equal 1, FieldCase.where(user: @user, creation_key: key).count
  end

  test "create rejects pins" do
    sign_in @user

    assert_no_difference("FieldCase.count") do
      post field_cases_path, params: { pins: [ { kb_document_id: 1 } ] }, as: :json
    end
    assert_response :unprocessable_entity
  end

  test "submission recovers an owned turn by creation key or case id without writing" do
    sign_in @user
    kase = open_case(creation_key: SecureRandom.uuid)
    turn = admit(kase, message: "Er2", client_submission_id: "gateway-recovery").turn

    assert_no_changes -> { [ FieldCase.count, FieldTurn.count, turn.reload.updated_at ] } do
      [ { creation_key: kase.creation_key }, { field_case_id: kase.id } ].each do |scope|
        get submission_field_cases_path, params: scope.merge(client_submission_id: turn.client_submission_id)
        assert_response :success
        assert_equal "private, no-store", response.headers["Cache-Control"]
        assert_equal({ "field_case_id" => kase.id, "field_turn" => { "id" => turn.id } }, response.parsed_body)
      end
    end

    get submission_field_cases_path, params: { creation_key: kase.creation_key, client_submission_id: "unknown" }
    assert_response :not_found

    sign_in colleague
    get submission_field_cases_path, params: { field_case_id: kase.id, client_submission_id: turn.client_submission_id }
    assert_response :not_found
    get submission_field_cases_path, params: { creation_key: kase.creation_key, client_submission_id: turn.client_submission_id }
    assert_response :not_found
  end

  test "clearing document focus is limited to the owner and leaves the case state intact" do
    kase = open_case
    other_user = users(:two)
    foreign = open_case(account: other_user.account, user: other_user)
    document = KbDocument.create!(account: @account, display_name: "Tabla", s3_key: "replay/tabla.pdf")
    pins = [ { "kb_document_id" => document.id, "document_uid" => document.document_uid } ]
    assert FieldCases::Pins.call(account: @account, user: @user, field_case_id: kase.id, pins:).ok?
    before = kase.reload.attributes.slice("technical_state", "state_revision", "last_sequence")
    saved_pins = kase.document_focus
    sign_in @user

    post clear_document_focus_field_case_path(foreign), as: :json
    assert_response :not_found
    assert_equal saved_pins, kase.reload.document_focus

    post clear_document_focus_field_case_path(kase), as: :json
    assert_response :success
    assert_equal [], response.parsed_body.fetch("focus_ids")
    assert_empty kase.reload.document_focus
    assert_equal before, kase.attributes.slice("technical_state", "state_revision", "last_sequence")
  end

  test "index labels each case with the Santiago activity time" do
    sign_in @user
    later = open_case
    later.update!(title: "Motor", last_activity_at: Time.zone.local(2026, 12, 4, 15, 2))
    earlier = open_case
    earlier.update!(title: "Puerta", last_activity_at: Time.zone.local(2026, 12, 4, 14, 41))

    get field_cases_path

    assert_response :success
    cases = response.parsed_body.fetch("cases")
    assert_equal [ later.id, earlier.id ], cases.pluck("id")
    assert_equal "04-12-2026 15:02", cases[0]["activity_label"]
    assert_equal "04-12-2026 14:41", cases[1]["activity_label"]
    opened = Struct.new(:last_activity_at, :opened_at).new(nil, Time.zone.local(2026, 12, 4, 13, 5))
    assert_equal "04-12-2026 13:05", FieldCases::Presenter.activity_label(opened)
  end

  test "index and show stay inside the signed in technician" do
    sign_in @user
    own = open_case
    turn = admit(own, message: "mio", client_submission_id: "sub-http").turn
    close_turn(own, turn, published_text: "guardado", citations: [ { "page" => 7 } ])
    other = open_case(account: accounts(:climb), user: users(:two))
    hidden = open_case(user: colleague)

    get field_cases_path
    assert_response :success
    ids = response.parsed_body.fetch("cases").pluck("id")
    assert_includes ids, own.id
    assert_not_includes ids, other.id
    assert_not_includes ids, hidden.id

    get field_case_path(own)
    assert_response :success
    shown = response.parsed_body
    assert_equal "guardado", shown.dig("turns", 0, "response", "published_text")
    assert_equal [ { "page" => 7 } ], shown.dig("turns", 0, "response", "citations")
    assert_equal "completed", shown.dig("turns", 0, "status")
    assert_not shown.dig("turns", 0).key?("execution_token")

    get field_case_path(hidden)
    assert_response :not_found

    get turn_field_case_path(own, turn)
    assert_response :success
    assert_equal "guardado", response.parsed_body.dig("turn", "response", "published_text")

    sign_in users(:two)
    host! "ascensoresclimb.localhost"
    get field_case_path(own)
    assert_response :not_found
  end

  test "report downloads the recorded consultation and analysis" do
    sign_in @user
    kase = open_case
    turn = admit(kase, message: "La puerta del piso 3 vuelve a abrir.").turn
    close_turn(kase, turn, published_text: "El diagnóstico queda cerrado para la prueba reportada.", technical_state: {
      "v" => 1,
      "facts" => {
        "manufacturer" => { "value" => "OTIS", "status" => "known" },
        "model" => { "value" => "no confirmar", "status" => "unknown_confirmed" }
      },
      "identifiers" => [ { "value" => "GECB" } ]
    })

    get report_field_case_path(kase)

    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_match(/informe-caso-#{kase.id}\.pdf/, response.headers["Content-Disposition"])
    text = PDF::Reader.new(StringIO.new(response.body)).pages.map(&:text).join("\n")
    assert_includes text, "DANEBO VERTICAL - INFORME TECNICO"
    assert_includes text, "danebo.ai"
    assert_includes text, "Administración"
    assert_includes text, "La puerta del piso 3 vuelve a abrir."
    assert_includes text, "El diagnóstico queda cerrado para la prueba reportada."
    assert_includes text, "Fabricante: OTIS"
    assert_includes text, "GECB"
    assert_not_includes text, "no confirmar"
    assert_not_includes text, "690$"
  end

  test "report keeps the photo sent with the consultation" do
    sign_in @user
    photo = field_photo_for(@account)
    photo.update!(thumbnail_data: tiny_jpeg, thumbnail_content_type: "image/jpeg")
    kase = open_case
    turn = admit(kase, message: "Foto de la consola.", kind: "photo", field_photo_id: photo.id).turn
    close_turn(kase, turn, published_text: "La pantalla no se pudo leer.")

    get report_field_case_path(kase)

    assert_response :success
    text = PDF::Reader.new(StringIO.new(response.body)).pages.map(&:text).join("\n")
    assert_includes text, "Foto enviada con esta consulta."
    assert_includes text, "La pantalla no se pudo leer."
  end

  def tiny_jpeg
    Base64.decode64(
      "/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////2wBDAf//////////////////////////////////////////////////////////////////////////////////////wAARCAABAAEDASIAAhEBAxEB/8QAFQABAQAAAAAAAAAAAAAAAAAAAAb/xAAUEAEAAAAAAAAAAAAAAAAAAAAA/8QAFQEBAQAAAAAAAAAAAAAAAAAAAAX/xAAUEQEAAAAAAAAAAAAAAAAAAAAA/9oADAMBAAIQAxAAAAGf/9k="
    )
  end

  test "report footer uses the account host" do
    user = User.create!(email: "pilot-report@example.com", password: "password123", password_confirmation: "password123", account: accounts(:pilot))
    sign_in user
    host! "piloto.localhost"
    kase = open_case(account: accounts(:pilot), user:)
    turn = admit(kase, message: "La puerta no cierra.").turn
    close_turn(kase, turn, published_text: "El análisis queda publicado.")

    get report_field_case_path(kase)

    assert_response :success
    text = PDF::Reader.new(StringIO.new(response.body)).pages.map(&:text).join("\n")
    assert_includes text, "piloto.danebo.ai"
  end

  test "report stays inside the signed in technician" do
    sign_in @user
    hidden = open_case(user: colleague)

    get report_field_case_path(hidden)

    assert_response :not_found
  end
end
