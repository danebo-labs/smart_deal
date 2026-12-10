# frozen_string_literal: true

# Haiku runs against synthetic passages. The SDK double honors the case's
# manual filter. The browser requests exercise the actual case and pin routes.
abort "Use RAILS_ENV=test with BEDROCK_INFERENCE=blocked" unless Rails.env.test? && Rag::InferencePolicy.blocked?
abort "Set IDENTITY_REPLAY_LIVE=1 to call Haiku" unless ENV["IDENTITY_REPLAY_LIVE"] == "1"

require Rails.root.join("test/support/field_check_clarification_replay")
directory = Pathname(ENV.fetch("IDENTITY_REPLAY_DIRECTORY"))
config = ActiveRecord::Base.connection_db_config
abort "Requires the local test database" unless config.database == "smart_deal_test" &&
  %w[localhost 127.0.0.1 ::1].include?(config.configuration_hash[:host])

def run_context_turn(browser, user, directory, requests, name, message, **parameters)
  previous = requests.size
  FieldCheckClarificationReplay.login_as(user, scope: :user, store: false)
  events = Rag::ValidationCapture.capture do
    browser.post("/rag/ask", params: { question: message, client_submission_id: SecureRandom.uuid, **parameters }, as: :json)
  end
  response = browser.response.parsed_body
  record = events.reverse.find { |event| event["kind"] == "published_answer" }.to_h
  sent = events.reverse.find { |event| event["kind"] == "generator_evidence" }.to_h
  kase = FieldCase.find_by(id: response["field_case_id"])
  capture_folder = directory.join(name)
  FileUtils.mkdir_p(capture_folder)
  FieldIdentityReplay.write_json(capture_folder, "capture", Rag::ValidationCapture.export_capture(events, capture_folder, run_id: name))
  {
    "case_id" => kase&.id, "status" => response.dig("field_turn", "status"),
    "answer" => response["answer"], "spoken" => response["spoken"],
    "sources" => Array(record["citations"]).pluck("title"),
    "generator_uris" => Array(sent["rows"]).pluck("uri"),
    "cards" => Array(response.dig("manual_suggestion", "cards")).pluck("display_name"),
    "focus_action" => response.dig("manual_suggestion", "focus_action"),
    "focus" => kase&.document_focus&.pluck("kb_document_id"),
    "pending" => kase&.technical_state&.dig("pending_question", "question"),
    "observations" => Array(kase&.technical_state&.dig("observations")).pluck("text"),
    "retrieve_filters" => requests.drop(previous).map { |request| request.dig(:retrieval_configuration, :vector_search_configuration, :filter) }
  }
end

Warden.test_mode!
result = nil
ActiveRecord::Base.transaction do
  account = Account.find_or_create_by!(slug: "danebo-legacy")
  user = User.create!(account:, email: "replay-#{SecureRandom.hex(8)}@example.test", password: SecureRandom.hex(20))
  entries = Rag::DocumentIdentityCatalog.current.entries.index_by(&:display_name)
  case_81 = ENV["DIAGNOSTIC_CONTEXT_SCENARIO"] == "case81"
  names = [ "Codigos de Error BL6", "BL6-PLANO ELECTRICO" ]
  names << "Planos BLT" if case_81
  table, plan, foreign = names.map do |name|
    entry = entries.fetch(name)
    KbDocument.create!(account:, s3_key: entry.s3_key, document_uid: entry.document_id, display_name: name)
  end
  document = lambda do |row, key, text|
    {
      content: { text: },
      location: { type: "S3", s3_location: { uri: "s3://#{KbDocument::KB_BUCKET}/bulk_chunks/context-replay/#{key}.txt" } },
      metadata: { "account_id" => account.id.to_s, "canonical_name" => row.display_name,
        "original_source_uri" => row.canonical_uri, "document_id" => key, "aliases" => [ "BL6", "Er2" ], "page_number" => 1 },
      score: 0.98
    }
  end
  code_chunk = document.call(table, "table", "Tabla sintética BL6. Er2: circuito de enclavamiento de puertas abierto durante el viaje. Compruebe la paleta de la puerta y el circuito de enclavamiento.")
  plan_chunk = document.call(plan, "plan", "Plano sintético de banco de pruebas YIDA BL6. El recuadro «Serie de puertas de piso» identifica los contactos de enclavamiento de cada piso, conectados en serie. Este documento no contiene bornes reales.")
  foreign_chunk = if foreign
    document.call(foreign, "foreign", "Esquema sintético BLT de señales auxiliares de cabina. Los rótulos 7HL3 y 7HL4 corresponden a indicaciones de apertura y cierre.")
  end
  requests = []
  Aws.config[:bedrockagentruntime] = { stub_responses: { retrieve: ->(context) {
    request = context.params
    requests << request
    filter = request.dig(:retrieval_configuration, :vector_search_configuration, :filter).to_json
    chunks = if filter.include?(table.canonical_uri)
      [ code_chunk ]
    elsif request[:retrieval_query].to_s.match?(/plano|esquema|ubicaci[oó]n/i)
      case_81 ? [ foreign_chunk, code_chunk ] : [ plan_chunk, code_chunk ]
    else
      [ code_chunk ]
    end
    { retrieval_results: chunks }
  } } }
  browser = ActionDispatch::Integration::Session.new(Rails.application)
  opening = run_context_turn(browser, user, directory, requests, "opening", "Estoy viendo un BL6. El Er2.", creation_key: SecureRandom.uuid)
  case_id = opening.fetch("case_id")
  report = run_context_turn(browser, user, directory, requests, "report",
    "El historial muestra Er2 dos veces en el piso 3. ¿Qué significa que el circuito esté abierto?", field_case_id: case_id)
  if case_81
    location = run_context_turn(browser, user, directory, requests, "location",
      "¿Dónde se identifica el contacto de la puerta de piso en el plano del BL6?", field_case_id: case_id)
    result = {
      "model" => Rag::CompanionDirectAnswer::ANTHROPIC_MODEL_ID, "transport" => "synthetic_sdk_response",
      "opening" => opening, "report" => report, "location" => location,
      "checks" => {
        "report_saved" => report["observations"].any? { |observation| observation.include?("piso 3") },
        "report_advances_pending" => report["pending"].present? && report["pending"] != opening["pending"],
        "location_searched" => location["retrieve_filters"].one?,
        "location_keeps_pending" => report["pending"].present? && location["pending"] == report["pending"],
        "location_excludes_foreign_evidence" => location["generator_uris"].any? &&
          location["generator_uris"].none? { |uri| uri.to_s.include?("/foreign.txt") },
        "location_does_not_offer_uncited_plan" => location["cards"].exclude?(plan.display_name),
        "location_omits_foreign_source" => (location["cards"] + location["sources"]).none? { |name| name.start_with?(foreign.display_name) } &&
          location["answer"].present? && !location["answer"].match?(/7HL3|7HL4/)
      }
    }
    FieldIdentityReplay.write_json(directory, "summary", result)
    raise ActiveRecord::Rollback
  end
  FieldCheckClarificationReplay.login_as(user, scope: :user, store: false)
  browser.post("/pinned_documents", params: { field_case_id: case_id, kb_document_id: table.id, document_uid: table.document_uid }, as: :json)
  pin_status = browser.response.status
  location_question = "La placa del ascensor dice YIDA. ¿Dónde se identifica el contacto de la puerta de piso en el plano del BL6?"
  scoped = run_context_turn(browser, user, directory, requests, "scoped", location_question, field_case_id: case_id)
  if Rails.application.routes.url_helpers.respond_to?(:clear_document_focus_field_case_path)
    FieldCheckClarificationReplay.login_as(user, scope: :user, store: false)
    previous = requests.size
    browser.post("/field_cases/#{case_id}/clear_document_focus", as: :json)
    clear = { "http_status" => browser.response.status, "retrieve_calls" => requests.size - previous }
    reopened = run_context_turn(browser, user, directory, requests, "reopened", location_question, field_case_id: case_id)
  end
  result = {
    "model" => Rag::CompanionDirectAnswer::ANTHROPIC_MODEL_ID, "transport" => "synthetic_sdk_response",
    "opening" => opening, "report" => report, "scoped" => scoped, "pin_http" => pin_status,
    "clear" => clear, "reopened" => reopened,
    "checks" => {
      "opening_cites_table" => opening["sources"].any? { |title| title.start_with?(table.display_name) },
      "opening_keeps_focus_open" => opening["focus"].empty? && opening["cards"] == [ table.display_name ],
      "opening_searches_once_without_pin" => opening["retrieve_filters"].one? &&
        opening["retrieve_filters"].first.to_json.exclude?(table.canonical_uri),
      "opening_explains_without_confirming_cause" => opening["answer"].to_s.match?(/viaje.*(?:confirm|detect|recib)/im),
      "opening_asks_one_history_question" => opening["answer"].to_s.count("?") == 1 &&
        opening["pending"].to_s.match?(/mismo piso|varios|historial/i),
      "report_saved" => report["observations"].any? { |observation| observation.include?("piso 3") },
      "report_advances_pending" => report["pending"].present? && report["pending"] != opening["pending"],
      "manual_action_explains_scope" => opening["focus_action"] == "Buscar solo en este manual",
      "pin_narrows_retrieve" => scoped["retrieve_filters"].one? &&
        scoped["retrieve_filters"].first.to_json.include?(table.canonical_uri),
      "scoped_offers_plan" => scoped["cards"] == [ plan.display_name ] && scoped["focus"] == [ table.id ],
      "clear_does_not_search" => clear == { "http_status" => 200, "retrieve_calls" => 0 },
      "reopened_cites_plan" => reopened && reopened["focus"].empty? && reopened["sources"].any? { |title| title.start_with?(plan.display_name) }
    }
  }
  FieldIdentityReplay.write_json(directory, "summary", result)
  raise ActiveRecord::Rollback
end
Warden.test_reset!
puts JSON.pretty_generate(result)
exit(result.fetch("checks").values.all? ? 0 : 2)
