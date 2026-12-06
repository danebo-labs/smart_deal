# frozen_string_literal: true

require_relative "field_identity_replay"
require "warden/test/helpers"

# One synthetic operator, three turns of the real ask path.
# The passage is the only manual. No character or round cap is applied.
# Speech is measured: one current question, and that question does not also
# read a clause of the stored passage.
module FieldConvergenceReplay
  SYMPTOM = "El operador LMX-26 detiene la compuerta durante el cierre."
  QUESTION = "¿Qué tensión registraste en la entrada de señal justo antes de que se detuviera la compuerta?"
  CHECK = "Comprobación: registra la tensión de la entrada de señal justo antes de que se detenga la compuerta [1]."
  BACKED = "LMX-26, página 14. Si la entrada de señal mide 0 V entre J7-4 y J7-9 justo antes de detenerse la compuerta, la corrección documentada es reponer el conector J7 y después verificar el cierre en una maniobra normal."
  AMBIGUOUS = "LMX-26, página 14. Si la entrada de señal mide 0 V entre J7-4 y J7-9, la corrección documentada es reponer el conector J7. Si esa entrada mide la tensión nominal y la compuerta se detiene, la corrección documentada es revisar el operador."
  SOURCE = "s3://#{KbDocument::KB_BUCKET}/replay/LMX-26.pdf"
  TITLE = "LMX-26 Manual de servicio"
  READING = "Medí 0 V entre J7-4 y J7-9 justo antes de que se detuviera la compuerta."
  SCENARIOS = {
    "backed" => [ READING, BACKED ],
    "ambiguous" => [ "¿Qué corrijo ahora?", AMBIGUOUS ],
    "mixed" => [
      "Medí 0 V entre J7-4 y J7-9. Reconecté el conector J7. En una maniobra normal la compuerta terminó el ciclo y no volvió a detenerse.",
      BACKED
    ]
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
      @current_passage = BACKED
      install_retrieve_fixture(account)
      Warden.test_mode!
      rows = SCENARIOS.map do |name, (message, passage)|
        @current_passage = passage
        kase = seed_case(user, account, passage:)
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
    owner = self
    Aws.config[:bedrockagentruntime] = {
      stub_responses: {
        retrieve: lambda { |context|
          requests << context.params
          { retrieval_results: [
            { content: { text: owner.current_passage }, location: { type: "S3", s3_location: { uri: SOURCE } },
              metadata: owner.metadata(account), score: 0.9 }
          ] }
        }
      }
    }
  end

  def current_passage
    @current_passage
  end

  def seed_case(user, account, passage:)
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
                "why" => "La tensión de la entrada orienta la corrección del cierre." }
    error = Rag::ActiveEpisodeTurn.apply_next_step!(episode, Rag::NextStep::Decision.new(action: :new, pending:,
      line: QUESTION, deferral: nil, reason: nil), cid)
    raise error if error

    published = [ CHECK, QUESTION ].join("\n\n")
    chunks = [ { content: passage, location_uri: SOURCE, metadata: metadata(account) } ]
    recorded = Rag::CompanionCaseRecord.record(state: {}, episode_id: kase.episode_id, chunks:, published_text: published,
      correlation_id: cid, outcome: "published")
    state = episode.to_h.merge("case_evidence" => recorded.state)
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
    spoken = turn.response["spoken"].to_s
    pending = after["pending_question"]&.dig("question")
    raw = events.reverse.find { |event| event["kind"] == "interpreter_raw" }&.dig("tool_input")
    route = events.find { |event| event["kind"] == "route_decision" }
    followup = events.reverse.find { |event| event["kind"] == "companion_followup" }
    outcome = events.reverse.find { |event| event["kind"] == "check_outcome" }
    citations = Array(events.reverse.find { |event| event["kind"] == "published_answer" }&.[]("citations"))
    reported = this_turn_fragments(message, after, turn)
    repeated = pending == QUESTION
    row = {
      "message" => message, "http_status" => browser.response.status, "raw_move" => raw&.dig("move"),
      "route" => route&.slice("route", "condition", "retrieval"), "retrieve_calls" => @retrieves.size - requests,
      "followup" => followup&.slice("action", "reason", "selected_question"),
      "published" => answer, "spoken" => spoken, "spoken_chars" => spoken.length,
      "question_mentions" => question_mentions(spoken, pending),
      "passage_sentence_spoken" => passage_sentence_spoken?(spoken, @current_passage, pending),
      "pending" => pending, "repeated_question" => repeated, "reported_fragment" => reported.any?,
      "passage_fragment" => passage_fragment?(answer, citations, @current_passage),
      "unverified" => Array(outcome&.dig("unverified")),
      "closed" => pending.nil?, "turn_status" => turn.status,
      "response" => (browser.response.parsed_body unless browser.response.status == 200 && turn.status == "completed")
    }
    scenario_passed = case name
    when "backed"
      reported.any? && pending.present? && !repeated && followup&.dig("action") == "new" &&
        passage_fragment?(answer, citations, @current_passage) &&
        answer.exclude?(I18n.t("rag.uncited_technical_answer")) &&
        spoken_once?(spoken, pending) && spoken.exclude?(QUESTION) && spoken.count("?") <= 1 &&
        !passage_sentence_spoken?(spoken, @current_passage, pending)
    when "ambiguous"
      repeated && followup&.dig("action") == "repeat" &&
        spoken_once?(spoken, pending) && spoken.count("?") <= 1 &&
        !passage_sentence_spoken?(spoken, @current_passage, pending)
    when "mixed"
      reported.any? && pending.nil? && row["unverified"].empty? &&
        spoken.present? && spoken.exclude?("?")
    end
    passed = browser.response.status == 200 && turn.status == "completed" && scenario_passed
    row.merge("passed" => passed)
  end

  def question_mentions(spoken, question)
    return spoken.to_s.count("?") if question.blank?

    spoken.to_s.scan(question).size
  end

  def spoken_once?(spoken, question)
    question.present? && question_mentions(spoken, question) == 1
  end

  # A clause of the stored passage in the speech, or a spoken clause that is
  # itself a fragment of that passage. The question and the execution
  # condition are the step, so they are not counted as a reread.
  def passage_sentence_spoken?(spoken, passage, question)
    body = spoken.to_s
    body = body.sub(question.to_s, "") if question.present?
    body = body.split(Rag::PendingQuestion::SENTENCE_BREAK).reject { |sentence|
      sentence.match?(FieldCases::SpokenAnswer::EXECUTION_CONDITION)
    }.join(" ")
    passage_clauses(passage).any? { |clause| body.include?(clause) } ||
      passage_clauses(body).any? { |clause| Rag::TurnPerception.locate(clause, passage.to_s)["status"] == "located" }
  end

  def passage_clauses(text)
    Rag::TurnSpans.fragments(text.to_s, Rag::TurnSpans::CLAUSE, source: "document").filter_map do |span|
      clause = span.text.strip.sub(/[#{Regexp.escape(Rag::TurnSpans::TRAILING_DELIMITER)}]+\z/, "")
      clause if clause.split.size >= Rag::CompanionClaimBacking::MIN_BACKING_WORDS
    end
  end

  def this_turn_fragments(message, after, turn)
    cid = turn.correlation_id
    replies = Array(after["replies"]).select { |entry| entry["cid"] == cid }.filter_map do |entry|
      text = span_text(message, entry)
      entry.merge("text" => text) if text.present? && Rag::TurnPerception.locate(text, message)["status"] == "located"
    end
    observations = Array(after["observations"]).select { |entry| entry["correlation_id"] == cid }.filter_map do |entry|
      text = entry["text"].to_s
      { "state" => "observation", "text" => text } if text.present? && Rag::TurnPerception.locate(text, message)["status"] == "located"
    end
    replies + observations
  end

  def passage_fragment?(answer, citations, passage)
    quoted = Array(citations).filter_map { |item| item["matched_excerpt"] || item["tooltip_excerpt"] }
    (quoted + Rag::TurnSpans.new(answer.to_s).to_prompt.map { |row| row.fetch("text") }).any? do |text|
      literal = unwrap_quote(text)
      literal.include?(" ") && Rag::TurnPerception.locate(literal, passage)["status"] == "located"
    end
  end

  def unwrap_quote(text)
    literal = text.to_s.strip
    literal = literal.delete_prefix("«").delete_prefix("“").delete_prefix("\"")
    literal.delete_suffix("»").delete_suffix("”").delete_suffix("\"").strip
  end

  def span_text(message, entry)
    return "" unless entry["a"] && entry["b"]

    message[entry["a"]...entry["b"]].to_s
  end
end
