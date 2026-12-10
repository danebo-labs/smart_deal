# frozen_string_literal: true

require_relative "field_identity_replay"
require "warden/test/helpers"

module FieldCheckClarificationReplay
  SYMPTOM = "El operador LMX-26 detiene la compuerta durante el cierre."
  QUESTION = "¿Qué tensión registraste en la entrada de señal justo antes de que se detuviera la compuerta?"
  CHECK = "Comprobación: registra la tensión de la entrada de señal justo antes de que se detenga la compuerta [1]."
  PASSAGE = "LMX-26 — entrada de señal de cierre, página 14. Para esta comprobación, registra la tensión entre los bornes J7-4 (señal) y J7-9 (común) justo antes de que se detenga la compuerta."
  PASSAGE_WITHOUT_POINT = "LMX-26. Registra la tensión de la entrada de señal justo antes de que se detenga la compuerta."
  ALTERNATE = "¿Qué tensión registraste en la alimentación del operador?"
  PASSAGE_BOTH = "LMX-26. La entrada de señal se mide entre los bornes J7-4 y J7-9. La alimentación del operador se mide entre los bornes K2-1 y K2-2."
  SOURCE = "s3://#{KbDocument::KB_BUCKET}/replay/LMX-26.pdf"
  TITLE = "LMX-26 Manual de servicio"
  MIXED = "Medí 23,8 Vcc entre J7-4 y J7-9 justo antes de que se detuviera la compuerta. ¿Era ese el punto que me pedías?"
  MIXED_HISTORY = "El historial muestra dos paradas en el piso 3. ¿En qué bornes mido esa tensión?"
  MIXED_MATCHED = "Medí en la entrada de señal justo antes de que se detuviera la compuerta: 23,8 Vcc. ¿Es la comprobación que querías?"
  SCENARIOS = {
    "supported" => [ "¿Dónde mido eso?", PASSAGE ],
    "explicit_review" => [ "Aclárame la comprobación anterior. ¿En qué puntos se mide esa tensión?", PASSAGE ],
    "without_ledger" => [ "¿A qué borne te refieres?", nil ],
    "missing_detail" => [ "¿En qué punto saco la lectura?", PASSAGE_WITHOUT_POINT ],
    "mixed" => [ MIXED, PASSAGE ],
    "mixed_matched" => [ MIXED_MATCHED, PASSAGE ],
    "mixed_history" => [ MIXED_HISTORY, PASSAGE ],
    "ambiguous" => [ "¿Dónde mido eso?", PASSAGE_BOTH, ALTERNATE ],
    "selected_alternate" => [ "¿En qué bornes mido la alimentación del operador?", PASSAGE_BOTH, ALTERNATE ]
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
      identifier = SecureRandom.hex(8)
      account = Account.find_or_create_by!(slug: "danebo-legacy")
      user = User.create!(account: account, email: "replay-#{identifier}@example.test", password: SecureRandom.hex(20))
      KbDocument.create!(account: account, s3_key: SOURCE, display_name: TITLE)
      @retrieves = []
      install_retrieve_fixture(account)
      Warden.test_mode!
      selected = ENV["CHECK_REPLAY_SCENARIOS"].to_s.split(",").map(&:strip).presence
      rows = SCENARIOS.select { |name, _| selected.nil? || selected.include?(name) }.map do |name, (message, passage, alternate)|
        kase = seed_case(user, account, passage:, alternate:)
        run_turn(directory.join(name), user, kase, name, message)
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

  def metadata(account)
    { "account_id" => account.id.to_s, "canonical_name" => TITLE, "original_filename" => "LMX-26.pdf",
      "original_source_uri" => SOURCE, "page_number" => 14 }
  end

  def install_retrieve_fixture(account)
    requests = @retrieves
    response = { retrieval_results: [
      { content: { text: PASSAGE }, location: { type: "S3", s3_location: { uri: SOURCE } }, metadata: metadata(account), score: 0.9 }
    ] }
    Aws.config[:bedrockagentruntime] = {
      stub_responses: { retrieve: lambda { |context| requests << context.params; response } }
    }
  end

  def seed_case(user, account, passage:, alternate: nil)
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
    episode.write_fact!("model", status: "known", value: "LMX-26", correlation_id: cid, at: turn.admitted_at.iso8601)
    targets = [ { "item" => TITLE, "document_key" => SOURCE, "filename" => "LMX-26.pdf", "page" => "14" } ]
    pending = { "type" => "documented_context", "question" => QUESTION, "purpose" => "diagnostic", "targets" => targets,
                "why" => "La tensión de la entrada orienta la comprobación de la señal de cierre." }
    pending["shown"] = { "question" => alternate, "targets" => targets } if alternate
    error = Rag::ActiveEpisodeTurn.apply_next_step!(episode, Rag::NextStep::Decision.new(action: :new, pending:,
      line: QUESTION, deferral: nil, reason: nil), cid)
    raise error if error

    published = [ CHECK, QUESTION ].join("\n\n")
    chunks = [ { content: passage, location_uri: SOURCE, metadata: metadata(account) } ]
    recorded = Rag::CompanionCaseRecord.record(state: {}, episode_id: kase.episode_id, chunks:, published_text: published,
      correlation_id: cid, outcome: "published")
    state = episode.to_h.merge("case_evidence" => passage ? recorded.state : {})
    closed = FieldCases::CloseTurn.call(account:, user:, field_case_id: kase.id, turn_id: turn.id,
      attempt: turn.attempt, execution_token: turn.execution_token, expected_state_revision: turn.base_state_revision,
      outcome: "completed", response: { published_text: published, citations: [], provenance: [] },
      technical_state: state, checkpoint: episode.to_h)
    raise "Seed publication failed: #{closed.inspect}" unless closed.ok?

    kase.reload
  end

  def run_turn(folder, user, kase, name, message)
    requests = @retrieves.size
    before = kase.technical_state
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
    raw = events.reverse.find { |event| event["kind"] == "interpreter_raw" }&.dig("tool_input")
    route = events.find { |event| event["kind"] == "route_decision" }
    recorded_citations = events.reverse.find { |event| event["kind"] == "published_answer" }&.fetch("citations", [])
    calls = @retrieves.size - requests
    held = before.fetch("pending_question").except("asked_cid") == after["pending_question"]&.except("asked_cid") &&
      Rag::AnswerContract.open_parts(Rag::ActiveEpisode.parse(after)).any?
    reply = Array(after["replies"]).find do |entry|
      %w[complete partial].include?(entry["state"]) && entry["cid"] == turn.correlation_id &&
        entry["q"] == before.dig("pending_question", "id") && message[entry.fetch("a")...entry.fetch("b")].include?("23,8 Vcc")
    end
    row = {
      "message" => message, "http_status" => browser.response.status, "raw_move" => raw&.dig("move"),
      "route" => route, "retrieve_calls" => calls, "published" => answer, "same_pending" => held, "reply" => reply,
      "cited_sources" => Array(recorded_citations).map { |citation| citation.slice("number", "title", "page", "matched_excerpt") },
      "turn_status" => turn.status,
      "evidence_reuse" => events.find { |event| event["kind"] == "check_review_evidence" }&.slice("source_numbers", "bedrock_calls"),
      "response" => (browser.response.parsed_body unless browser.response.status == 200 && turn.status == "completed")
    }
    points = %w[J7-4 J7-9].all? { |point| answer.include?(point) } && recorded_citations.present?
    abstained = answer.include?(I18n.t("rag.companion_contract_invalid", locale: :es))
    row["abstained"] = abstained
    passed = case name
    when "supported", "explicit_review" then calls.zero? && points && held && reply.nil?
    when "without_ledger" then calls.positive? && points && held && reply.nil?
    when "missing_detail"
      calls.zero? && held && reply.nil? && answer.exclude?("J7-") &&
        answer.include?(I18n.t("rag.check_review_missing_detail", locale: :es, detail: "").delete_suffix("."))
    when "mixed", "mixed_matched"
      observed = Array(after["observations"]).any? { |entry| entry.fetch("text").include?("23,8 Vcc") }
      # The technician did not name the terminals in mixed_matched, so the
      # answer names them. Neither mixed turn may end in the abstention line.
      named = name == "mixed" || %w[J7-4 J7-9].all? { |point| answer.include?(point) }
      calls.positive? && reply.present? && observed && (name == "mixed" || reply["state"] == "complete") && !abstained && named
    when "mixed_history"
      observed = Array(after["observations"]).any? { |entry| entry.fetch("text").include?("dos paradas en el piso 3") }
      observed && held && reply.nil? && points && !abstained
    when "ambiguous"
      open = Rag::AnswerContract.open_parts(Rag::ActiveEpisode.parse(after))
      calls.zero? && held && reply.nil? && open.size == 2 && answer.exclude?("J7-") && answer.exclude?("K2-") &&
        answer.include?(QUESTION) && answer.include?(ALTERNATE)
    when "selected_alternate"
      calls.zero? && held && reply.nil? && recorded_citations.present? &&
        %w[K2-1 K2-2].all? { |point| answer.include?(point) } && answer.exclude?("J7-")
    end
    row.merge("passed" => browser.response.status == 200 && turn.status == "completed" && passed)
  end
end
