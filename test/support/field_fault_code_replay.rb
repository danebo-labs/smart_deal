# frozen_string_literal: true

require_relative "field_identity_replay"
require "warden/test/helpers"

# A fault code answered from its table row, and a follow-up that asks where
# the component appears. Live Haiku interpretation and generation through the
# field-case HTTP route; synthetic Retrieve responses keyed on the query, so a
# search that does not name the component never sees the schematic. The table
# keeps the shape the pilot index gives the MPK 708A list (five columns, the
# last «Método de Reanudar», two E2 rows); the model name is synthetic.
module FieldFaultCodeReplay
  MODEL = "MPX-90"
  SYMPTOM = "El ascensor quedó detenido entre pisos."
  TABLE = "MPX-90 — Listado de fallas, página 41.\n" \
          "| Código | Descripción | Display piso | Computador registra | Método de Reanudar |\n" \
          "| E1 | Circuito de Seguridad abierto | SÍ | SÍ | Revisar Circuito de Seguridad y normalizar |\n" \
          "| E2 | Cerradura de puerta dañada | SÍ | SÍ | Cerrar Cerradura |\n" \
          "| E2 | Cerradura de puerta abierta, detiene el ascensor | SÍ | SÍ | Cerrar Cerradura |\n" \
          "| E3 | No se detecta zona de puertas o pasan más de 10 seg. | NO | NO | Solo se registra |"
  SCHEMATIC = "MPX-90 — Esquema de la serie de seguridad, página 57. Los contactos de cerradura de las puertas de piso, " \
              "CP1 a CP6, van en serie entre los bornes X3-13 y X3-14 de la placa. La maniobra lee el cierre de cerraduras en X3-14."
  DEFINITION = "Cerradura de puerta abierta, detiene el ascensor"
  RESUME = "Cerrar Cerradura"
  SOURCE = "s3://#{KbDocument::KB_BUCKET}/replay/MPX-90.pdf"
  TITLE = "MPX-90 Manual de maniobra"
  PRIOR = "En la MPX-90, E2 indica «Cerradura de puerta abierta, detiene el ascensor» [1]. En la práctica, la maniobra " \
          "perdió la confirmación de cierre de una puerta de piso.\n\n¿Se repite en el mismo piso o en varios?"
  SCENARIOS = {
    "report" => [ :symptom, "Es una MPX-90. En el historial aparece E2 dos veces, las dos en el piso 3." ],
    "concrete_question" => [ :symptom, "La MPX-90 marca E2. ¿Qué tiene que pasar para que vuelva a andar?" ],
    "where_contact" => [ :answered, "¿Dónde aparece el contacto?" ],
    # The pilot index holds no MPK 708A schematic: the answer names what is missing.
    "where_contact_unindexed" => [ :answered, "¿Dónde aparece el contacto?" ]
  }.freeze

  extend Warden::Test::Helpers
  module_function

  def run(directory)
    FileUtils.mkdir_p(directory.parent)
    Dir.mkdir(directory)
    rows = nil
    raise "Requires the local test database" unless ActiveRecord::Base.connection_db_config.database == "smart_deal_test" &&
      %w[localhost 127.0.0.1 ::1].include?(ActiveRecord::Base.connection_db_config.configuration_hash[:host])

    ActiveRecord::Base.transaction do
      account = Account.find_or_create_by!(slug: "danebo-legacy")
      user = User.create!(account: account, email: "replay-#{SecureRandom.hex(8)}@example.test", password: SecureRandom.hex(20))
      document = KbDocument.create!(account: account, s3_key: SOURCE, display_name: TITLE, document_uid: SecureRandom.uuid)
      @queries = []
      @schematic = true
      install_retrieve_fixture(account)
      Warden.test_mode!
      selected = ENV["FAULT_CODE_REPLAY_SCENARIOS"].to_s.split(",").map(&:strip).presence
      rows = Rag::DocumentIdentityCatalog.with_catalog(catalog(account, document)) do
        SCENARIOS.select { |name, _| selected.nil? || selected.include?(name) }.map do |name, (seed, message)|
          @schematic = name != "where_contact_unindexed"
          kase = seed_case(user, account, seed)
          run_turn(directory.join(name), user, kase, name, message)
        end
      end
      raise ActiveRecord::Rollback
    end
    result = {
      "model" => Rag::TurnInterpreter::MODEL_ID, "generation_model" => Rag::CompanionDirectAnswer::ANTHROPIC_MODEL_ID,
      "retrieve_transport" => "synthetic_sdk_response", "live" => rows, "passed" => rows.all? { |row| row.fetch("passed") }
    }
    FieldIdentityReplay.write_json(directory, "summary", result)
    result
  ensure
    Warden.test_reset! if Warden.respond_to?(:test_reset!)
  end

  # The pilot catalog lists MPK708A for its fault list; the replay lists its
  # synthetic model the same way, so the identity is confirmed as in the pilot.
  def catalog(account, document)
    Rag::DocumentIdentityCatalog.new({ "documents" => [
      { "account_id" => account.id.to_s, "document_id" => document.document_uid, "s3_key" => document.s3_key,
        "display_name" => TITLE, "brands" => [], "designators" => [ MODEL ], "generic" => false, "confirmed" => true,
        "role" => "component" }
    ] })
  end

  def metadata(account, page)
    { "account_id" => account.id.to_s, "canonical_name" => TITLE, "original_filename" => "MPX-90.pdf",
      "original_source_uri" => SOURCE, "page_number" => page }
  end

  def result_for(account, text, page, score)
    { content: { text: }, location: { type: "S3", s3_location: { uri: SOURCE } }, metadata: metadata(account, page), score: }
  end

  def install_retrieve_fixture(account)
    queries = @queries
    replay = self
    Aws.config[:bedrockagentruntime] = {
      stub_responses: { retrieve: lambda { |context|
        query = context.params.dig(:retrieval_query, :text).to_s
        queries << query
        results = [ result_for(account, TABLE, 41, 0.8) ]
        results.unshift(result_for(account, SCHEMATIC, 57, 0.9)) if replay.schematic? && query.match?(/cerradura/i)
        { retrieval_results: results }
      } }
    }
  end

  def schematic?
    @schematic
  end

  def seed_case(user, account, seed)
    admission = FieldCases::OpenText.call(account:, user:, creation_key: SecureRandom.uuid,
      client_submission_id: SecureRandom.uuid, message: SYMPTOM)
    raise "Seed admission failed: #{admission.inspect}" unless admission.created?

    turn = admission.turn
    kase = admission.field_case
    cid = turn.correlation_id
    episode = Rag::ActiveEpisode.open(correlation_id: cid, now: turn.admitted_at)
    episode.episode_id = kase.episode_id
    episode.assign_goal!(SYMPTOM, correlation_id: cid)
    episode.append_observation!(SYMPTOM, correlation_id: cid)
    published = "¿Qué equipo es y qué código o mensaje registró la maniobra?"
    state = episode.to_h
    if seed == :answered
      at = turn.admitted_at.iso8601
      episode.write_fact!("model", status: "known", value: MODEL, correlation_id: cid, at:)
      episode.write_fact!("fault_code", status: "known", value: "E2", correlation_id: cid, at:)
      episode.append_observation!("E2 aparece dos veces en el historial, las dos en el piso 3", correlation_id: cid)
      published = PRIOR
      chunks = [ { content: TABLE, location_uri: SOURCE, metadata: metadata(account, 41) } ]
      recorded = Rag::CompanionCaseRecord.record(state: {}, episode_id: kase.episode_id, chunks:, published_text: published,
        correlation_id: cid, outcome: "published")
      state = episode.to_h.merge("case_evidence" => recorded.state)
    end
    closed = FieldCases::CloseTurn.call(account:, user:, field_case_id: kase.id, turn_id: turn.id,
      attempt: turn.attempt, execution_token: turn.execution_token, expected_state_revision: turn.base_state_revision,
      outcome: "completed", response: { published_text: published, citations: [], provenance: [] },
      technical_state: state, checkpoint: episode.to_h)
    raise "Seed publication failed: #{closed.inspect}" unless closed.ok?

    kase.reload
  end

  def sentences(text)
    text.to_s.split(/(?<=[.!?])\s+|\n+/).map(&:strip).reject(&:empty?)
  end

  def run_turn(folder, user, kase, name, message)
    queries = @queries.size
    login_as(user, scope: :user)
    browser = ActionDispatch::Integration::Session.new(Rails.application)
    events = Rag::ValidationCapture.capture do
      browser.post("/rag/ask", params: { field_case_id: kase.id, client_submission_id: SecureRandom.uuid, question: message }, as: :json)
    end
    turn = kase.field_turns.order(:sequence).last
    after = kase.reload.technical_state
    FieldIdentityReplay.write_json(folder, "capture", Rag::ValidationCapture.export_capture(events, folder, run_id: turn.correlation_id))
    FieldIdentityReplay.write_json(folder, "reloaded_state", after)
    answer = turn.response["published_text"].to_s
    citations = Array(events.reverse.find { |event| event["kind"] == "published_answer" }&.fetch("citations", []))
    searched = @queries.drop(queries)
    abstained = answer.include?(I18n.t("rag.companion_contract_invalid", locale: :es))
    row = {
      "message" => message, "http_status" => browser.response.status, "turn_status" => turn.status,
      "raw_move" => events.reverse.find { |event| event["kind"] == "interpreter_raw" }&.dig("tool_input", "move"),
      "route" => events.find { |event| event["kind"] == "route_decision" }, "queries" => searched, "published" => answer,
      "cited_sources" => citations.map { |citation| citation.slice("number", "title", "page", "matched_excerpt") },
      "abstained" => abstained, "questions" => answer.count("?")
    }
    checks = case name
    when "report"
      {
        "definition_quoted" => answer.include?(DEFINITION), "resume_condition" => answer.include?(RESUME),
        "in_practice" => answer.include?("En la práctica"), "uses_history" => answer.include?("piso 3"),
        "one_question" => row["questions"] <= 1
      }
    when "concrete_question"
      { "resume_condition_first" => sentences(answer).first(2).any? { |sentence| sentence.include?(RESUME) },
        "definition_quoted" => answer.include?(DEFINITION) }
    when "where_contact"
      { "searched_component" => searched.any? { |query| query.match?(/cerradura/i) },
        "schematic_terminals" => %w[X3-13 X3-14].all? { |point| answer.include?(point) },
        "schematic_cited" => citations.any? { |citation| citation["page"].to_s == "57" } }
    when "where_contact_unindexed"
      { "searched_component" => searched.any? { |query| query.match?(/cerradura/i) },
        "no_invented_terminals" => answer.exclude?("X3-"),
        "names_missing_reference" => answer.match?(/esquema|plano|diagrama/i) }
    end
    checks = checks.merge("searched" => searched.any?, "not_abstained" => !abstained)
    row.merge("checks" => checks,
      "passed" => browser.response.status == 200 && turn.status == "completed" && checks.values.all?)
  end
end
