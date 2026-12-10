# frozen_string_literal: true

# Uses a synthetic table and an SDK Retrieve double. Haiku handles the live
# interpretation and generation. All local database writes roll back.
abort "Use RAILS_ENV=test" unless Rails.env.test?
abort "Set IDENTITY_REPLAY_LIVE=1 to call Haiku" unless ENV["IDENTITY_REPLAY_LIVE"] == "1"
abort "Set BEDROCK_INFERENCE=blocked to use the pilot's direct generation route" unless Rag::InferencePolicy.blocked?

require Rails.root.join("test/support/field_check_clarification_replay")
directory = Pathname(ENV.fetch("IDENTITY_REPLAY_DIRECTORY"))
config = ActiveRecord::Base.connection_db_config
abort "Requires a local test database" unless config.database == "smart_deal_test" &&
  %w[localhost 127.0.0.1 ::1].include?(config.configuration_hash[:host])

result = nil
Warden.test_mode!
ActiveRecord::Base.transaction do
  account = Account.find_or_create_by!(slug: "danebo-legacy")
  user = User.create!(account:, email: "replay-#{SecureRandom.hex(8)}@example.test", password: SecureRandom.hex(20))
  entries = Rag::DocumentIdentityCatalog.current.entries.select { |entry| entry.designators.include?("BL6") }
  documents = entries.to_h do |entry|
    document = KbDocument.create!(account:, s3_key: entry.s3_key, document_uid: entry.document_id, display_name: entry.display_name)
    [ entry.display_name, document ]
  end
  table = documents.fetch(ENV.fetch("BL6_REPLAY_TABLE", "Codigos de Error BL6"))
  requests = []
  source = table.canonical_uri
  chunk = {
    content: { text: "Tabla de prueba del controlador BL6. Código Er2: fallo de señal de puerta en el banco de pruebas." },
    location: { type: "S3", s3_location: { uri: "s3://#{KbDocument::KB_BUCKET}/bulk_chunks/replay-bl6/chunk_p1_2.txt" } },
    metadata: { "account_id" => account.id.to_s, "canonical_name" => table.display_name, "original_source_uri" => source,
      "document_id" => "replay-bl6", "aliases" => [ "BL6", "Er2" ], "page_number" => 1 },
    score: 0.98
  }
  Aws.config[:bedrockagentruntime] = { stub_responses: { retrieve: ->(context) {
    requests << context.params
    { retrieval_results: [ chunk ] }
  } } }
  FieldCheckClarificationReplay.login_as(user, scope: :user)
  browser = ActionDispatch::Integration::Session.new(Rails.application)
  events = Rag::ValidationCapture.capture do
    browser.post("/rag/ask", params: { creation_key: SecureRandom.uuid, client_submission_id: SecureRandom.uuid,
      question: "estoy con un bl6 y estoy viendo el codigo de error Er2" }, as: :json)
  end
  response = browser.response.parsed_body
  publication = events.reverse.find { |event| event["kind"] == "published_answer" }.to_h
  cards = Array(response.dig("manual_suggestion", "cards")).pluck("display_name")
  citations = Array(publication["citations"])
  cited_table = citations.any? { |citation| citation.dig("metadata", "original_source_uri") == source }
  result = { "http_status" => browser.response.status, "published" => publication["answer"],
    "citations" => citations, "cards" => cards, "retrieve_calls" => requests.size,
    "passed" => browser.response.status == 200 && cited_table && cards == [ table.display_name ] && requests.size == 1 }
  FileUtils.mkdir_p(directory)
  FieldIdentityReplay.write_json(directory, "capture", Rag::ValidationCapture.export_capture(events, directory, run_id: "bl6-manual-suggestion"))
  FieldIdentityReplay.write_json(directory, "summary", result)
  raise ActiveRecord::Rollback
end
Warden.test_reset!
puts JSON.pretty_generate(result)
exit(result.fetch("passed") ? 0 : 2)
