# frozen_string_literal: true

require 'test_helper'

class DashboardControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    # Cost dashboard is the subject of this file. Pin the kill-switch off:
    # a local `.env` with ACTIVITY_DASHBOARD_ENABLED=true (demo) would
    # otherwise 302 every GET /dashboard to /actividad.
    @previous_activity_dashboard = ENV["ACTIVITY_DASHBOARD_ENABLED"]
    ENV.delete("ACTIVITY_DASHBOARD_ENABLED")
    CostMetric.destroy_all
    BedrockQuery.destroy_all
    sign_in users(:one), scope: :user
  end

  teardown do
    assign_env("ACTIVITY_DASHBOARD_ENABLED", @previous_activity_dashboard)
  end

  test 'should get index' do
    get dashboard_url
    assert_response :success
    assert_match(/Uso y consumo/, response.body)
    assert_match(/Costo por canal LLM/, response.body)
    assert_match(/Consultas chat hoy/, response.body)
    assert_match(/Desglose de costos \(hoy\)/, response.body)
    assert_match(/Consultas \(Bedrock Haiku\)/, response.body)
    assert_match(/Total hoy/, response.body)
    assert_no_match(/Vector Store/, response.body)
    assert_no_match(/Actualizar Métricas/, response.body)
    assert_no_match(/Documentos S3/, response.body)
  end

  test 'should return metrics as JSON' do
    get dashboard_metrics_url, as: :json
    assert_response :success

    json = JSON.parse(@response.body)
    assert json.key?('current')
    assert json.key?('monthly')
    assert json.key?('chart')
    assert json['monthly'].key?('total_cost')
    assert json['monthly'].key?('total_queries')
    assert_not json['monthly'].key?('avg_acu')
    assert json['chart'].key?('labels')
    assert json['chart'].key?('datasets')
    assert_equal Date.current.end_of_month.day, json['chart']['labels'].length
  end

  test 'shows estimated voice costs and reported tokens only for the current account' do
    own = users(:one)
    other = users(:two)
    common = { event: "voice_transcription", occurred_at: Time.current }
    PilotEvent.create!(**common, account_id: own.account_id, user_id: own.id,
      payload: { duration_seconds: 8, billed_seconds: 10, cost: 0.000111 })
    PilotEvent.create!(**common, account_id: own.account_id, user_id: own.id,
      payload: { duration_seconds: 45, billed_seconds: 45, cost: 0.0005, input_tokens: 9, output_tokens: 4 })
    PilotEvent.create!(**common, account_id: other.account_id, user_id: other.id,
      payload: { duration_seconds: 9999, cost: 100, total_tokens: 100000 })

    get dashboard_metrics_url, as: :json
    assert_response :success
    voice = response.parsed_body.fetch("voice")
    assert_equal [ 2, 53.0, 0.000611, 13, 1 ], voice.fetch("today").values_at("transcriptions", "duration_seconds", "estimated_cost_usd", "total_tokens", "token_reports")
    assert_equal [ own.id ], voice.dig("monthly", "per_user").pluck("user_id")
    assert_equal [ own.account_id ], voice.dig("monthly", "per_account").pluck("account_id")

    get dashboard_url
    assert_response :success
    assert_select "section[aria-labelledby='voice-usage-heading']", text: /Tokens informados/
    assert_includes response.body, own.email
    assert_not_includes response.body, other.email
  end

  test 'performance metrics use chat queries only' do
    BedrockQuery.create!(
      model_id: 'us.anthropic.claude-haiku-4-5-20251001-v1:0',
      input_tokens: 100,
      output_tokens: 50,
      latency_ms: 500,
      source: :query,
      created_at: Time.current
    )
    BedrockQuery.create!(
      model_id: 'claude-sonnet-4-6-direct',
      input_tokens: 1000,
      output_tokens: 200,
      latency_ms: 30_000,
      source: :ingestion_parse,
      created_at: Time.current
    )

    get dashboard_url
    assert_response :success
    assert_match(/Rendimiento consultas chat/, response.body)
    assert_match(/500ms/, response.body)
    assert_no_match(/30000ms/, response.body)
  end

  test 'redirects to the activity dashboard when the flag is enabled' do
    isolate_env("ACTIVITY_DASHBOARD_ENABLED", "true") do
      get dashboard_url
      assert_redirected_to activity_path
    end
  end

  test 'requires an authenticated user' do
    sign_out :user

    get dashboard_url
    assert_redirected_to new_user_session_path
  end

  test 'document table only lists documents of the host account' do
    own = kb_documents(:manual_uno)
    other = KbDocument.create!(
      s3_key: 'uploads/2026/otra_cuenta.pdf',
      display_name: 'Manual de otra cuenta',
      account: accounts(:climb)
    )

    get dashboard_url
    assert_response :success
    assert_match(own.display_name, response.body)
    assert_no_match(/#{Regexp.escape(other.display_name)}/, response.body)
  end
end
