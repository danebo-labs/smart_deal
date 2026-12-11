# frozen_string_literal: true

require_relative "field_identity_replay"
require "warden/test/helpers"

# Replays technician turns exactly as an exported production trace recorded
# them: the same messages, and for each turn the same passages Retrieve
# returned (several manuals, with their real names, pages and aliases) read
# against the application's own identity catalog. Live Haiku interpretation and
# generation through the field-case HTTP route; local database writes roll back.
# The trace directory is a `bin/pilot_metrics` export and stays out of git;
# its `sidecars/` folder holds each chunk's `.metadata.json` from the bucket,
# named <document>_<chunk>.
module FieldPilotTraceReplay
  # What the pilot reported on 2026-12-11 as noise: sentences about what a
  # source lacks, hedges about whose manual it is, and the applicability footer.
  FILLER = /
    no\s+est[aá]\s+definid | no\s+voy\s+a\s+suponer | no\s+dice\s+si | no\s+(?:lo\s+|la\s+)?indican?\s+las?\s+fuentes? |
    (?:las?\s+fuentes?|el\s+manual)\s+no\s+(?:lo\s+|la\s+)?(?:indican?|dicen?|fijan?|definen?|describen?) |
    no\s+confirm[eé]\s+que\s+sea | no\s+es\s+la\s+instrucci[oó]n | queda\s+pendiente | as[ií]\s+que\s+queda\s+abiert[oa] | queda\s+abiert[oa]\s+(?:si|qu[eé]|cu[aá]l)\b | sigue\s+pendiente | no\s+lo\s+vuelvo\s+a\s+pedir | el\s+t[eé]cnico\s+(?:reporta|informa|todav[ií]a) | no\s+confirma\s+(?:por\s+s[ií]|que) |
    quedaron\s+sin\s+verificar | para\s+aclarar\s+la\s+comprobaci[oó]n,\s+falta | la\s+referencia\s+describe\s+el\s+manual |
    identidad\s+de\s+este\s+equipo\s+no | no\s+pude\s+preparar | no\s+encuentro\s+en\s+la\s+documentaci | no\s+puedo\s+indicarle |
    asistencia\s+de\s+consulta | documentaci[oó]n\s+(?:cargada\s+)?no\s+(?:lo\s+)?(?:explica|trae|describe) | la\s+causa\s+queda |
    \bentendido\b | \banotado\b | usted\s+report | todav[ií]a\s+no\s+confirma | por\s+ahora\s+solo\s+sabemos | puedes\s+seguir\s+con\s+lo\s+que
  /ix
  SOURCE_JARGON = /\b(?:el|un|del)\s+listado\b|\bla\s+fila\b|\bde\s+la\s+fila\b/i

  # [case in the trace] => checks per turn, by position.
  SCENARIOS = {
    "monarch_err48" => { case_id: 89, turns: {
      1 => { names: [ /m[aá]quina de puerta/i, /CTB/, /l[ií]mite de apertura/i ], recommends: true },
      4 => { names: [ /CTB|m[aá]quina de puerta/i ] }
    } },
    "mcp7_how_to_check" => { case_id: 91, turns: {
      2 => { explains: true }
    } },
    "monarch_identity" => { case_id: 92, turns: {
      1 => { names: [ /CTB/, /l[ií]mite de apertura/i ] }
    } },
    # Afternoon of 2026-12-11, f0b292c9. A bare «si» to a yes/no question
    # was asked again twice.
    "monarch_yes_reply" => { case_id: 95, turns: {
      3 => { new_question: true }, 4 => { new_question: true }, 5 => { new_question: true }
    } },
    # The fault table belongs to the shared corpus. Each follow-up listed
    # the definition and the solutions again.
    "monarch_follow_ups" => { case_id: 96, turns: {
      1 => { names: [ /m[aá]quina de puerta/i, /CTB/, /l[ií]mite de apertura/i ] },
      2 => { no_restate: true }, 3 => { no_restate: true }, 4 => { no_restate: true }
    } },
    # «Sí, sí, yo bloqueo» answered the open question and the turn became
    # the unconfirmed-identity notice.
    "mcp7_blocked" => { case_id: 97, turns: {
      3 => { asks: true }
    } }
  }.freeze
  # Production account ids in the trace and the local accounts that play them.
  TRACE_ACCOUNTS = { "1" => "danebo-legacy", "3" => "danebo-pilot-elevator" }.freeze
  # The account the technician works from. Validation runs from Legacy;
  # PILOT_TRACE_TECHNICIAN=danebo-pilot-elevator replays the pilot account.
  TECHNICIAN_HOSTS = { "danebo-legacy" => "elevator.localhost", "danebo-pilot-elevator" => "piloto.localhost" }.freeze
  TECHNICIAN = ENV.fetch("PILOT_TRACE_TECHNICIAN", "danebo-legacy")

  extend Warden::Test::Helpers
  module_function

  def run(directory, trace:, scenarios: SCENARIOS)
    FileUtils.mkdir_p(directory.parent)
    Dir.mkdir(directory)
    raise "Requires the local test database" unless ActiveRecord::Base.connection_db_config.database == "smart_deal_test" &&
      %w[localhost 127.0.0.1 ::1].include?(ActiveRecord::Base.connection_db_config.configuration_hash[:host])

    report = JSON.parse(trace.join("report.json").read)
    captures = load_captures(trace)
    selected = ENV["PILOT_TRACE_SCENARIOS"].to_s.split(",").map(&:strip).presence
    chosen = scenarios.select { |name, _| selected.nil? || selected.include?(name) }
    rows = nil
    ActiveRecord::Base.transaction do
      # Each manual keeps the account that owns it in production, so a
      # shared-corpus manual reaches the pilot technician as it does there.
      @accounts = TRACE_ACCOUNTS.transform_values { |slug| Account.find_or_create_by!(slug: slug) }
      Rag::SharedManualCorpus.reset_account_ids!
      account = @accounts.values.find { |item| item.slug == TECHNICIAN }
      user = User.create!(account: account, email: "replay-#{SecureRandom.hex(8)}@example.test", password: SecureRandom.hex(20))
      create_documents(account, captures.values)
      @current = []
      install_retrieve_fixture
      Warden.test_mode!
      rows = Rag::DocumentIdentityCatalog.with_catalog(catalog(account)) do
        chosen.flat_map { |name, scenario| run_case(directory, name, scenario, report, captures, user, account) }
      end
      raise ActiveRecord::Rollback
    end
    result = {
      "model" => Rag::TurnInterpreter::MODEL_ID, "generation_model" => Rag::CompanionDirectAnswer::ANTHROPIC_MODEL_ID,
      "retrieve_transport" => "production_trace_passages", "live" => rows, "passed" => rows.all? { |row| row.fetch("passed") }
    }
    FieldIdentityReplay.write_json(directory, "summary", result)
    result
  ensure
    Warden.test_reset! if Warden.respond_to?(:test_reset!)
  end

  # field_turn_id => passages that turn's Retrieve returned.
  def load_captures(trace)
    Pathname.glob(trace.join("validation_captures/*/*/capture.json")).to_h do |path|
      events = JSON.parse(path.read).fetch("events")
      retrieval = events.find { |event| event["kind"] == "retrieval_results" }
      passages = Array(retrieval&.fetch("rows", nil)).map { |row| passage(row, path.dirname, trace.join("sidecars")) }
      [ events.filter_map { |event| event["field_turn_id"] }.first, passages ]
    end
  end

  def passage(row, folder, sidecars)
    text = row["text"].is_a?(Hash) ? folder.join(row["text"].fetch("path")).read : row["text"].to_s
    uri = row.fetch("uri")
    # The chunk's own sidecar, saved next to the export: what Retrieve
    # returns as metadata in production.
    sidecar = sidecars.join("#{uri.split('/').last(2).join('_')}.metadata.json")
    # Without the sidecar, the owner account is the chunk's folder, as the
    # bucket lays it out (bulk_chunks/<account>/...).
    metadata = sidecar.exist? ? JSON.parse(sidecar.read).fetch("metadataAttributes") : { "account_id" => uri[%r{/bulk_chunks/(\d+)/}, 1] }.compact
    original = metadata["original_source_uri"] || text[/\[SOURCE_URI: ([^\]]+)\]/, 1] || uri
    {
      text: text, uri: uri, original: original, score: row["score"] || 0.5, document: row["document"], page: row["page"],
      metadata: metadata
    }
  end

  def create_documents(account, passages_by_turn)
    passages_by_turn.flatten.uniq { |passage| passage[:original] }.each do |passage|
      key = passage[:original].delete_prefix("s3://#{KbDocument::KB_BUCKET}/")
      KbDocument.find_or_create_by!(s3_key: key) do |document|
        document.account = owner_of(passage[:metadata]["account_id"], account)
        document.display_name = passage[:document]
        document.document_uid = SecureRandom.uuid
      end
    end
  end

  def owner_of(trace_account_id, fallback)
    @accounts.fetch(trace_account_id.to_s, fallback)
  end

  # The application's catalog, each entry owned by the local account that
  # plays its production owner.
  def catalog(account)
    data = YAML.safe_load(Rails.root.join("config/document_identities.yml").read, permitted_classes: [ Date, Time ])
    documents = data.fetch("documents").map { |entry| entry.merge("account_id" => owner_of(entry["account_id"], account).id.to_s) }
    Rag::DocumentIdentityCatalog.new(data.merge("documents" => documents))
  end

  def install_retrieve_fixture
    Aws.config[:bedrockagentruntime] = {
      stub_responses: { retrieve: lambda { |_context|
        results = @current.map do |passage|
          { content: { text: passage[:text] }, location: { type: "S3", s3_location: { uri: passage[:uri] } },
            metadata: { "canonical_name" => passage[:document], "original_filename" => File.basename(passage[:original]),
                        "original_source_uri" => passage[:original], "page_number" => passage[:page] }
              .merge(passage[:metadata]).merge("account_id" => owner_of(passage[:metadata]["account_id"], @account).id.to_s),
            score: passage[:score] }
        end
        { retrieval_results: results }
      } }
    }
  end

  def run_case(directory, name, scenario, report, captures, user, account)
    @account = account
    thread = report.fetch("field_case_threads").find { |item| item["field_case_id"] == scenario[:case_id] }
    raise "Case #{scenario[:case_id]} is not in the trace" unless thread

    created = FieldCases::Create.call(account:, user:, creation_key: SecureRandom.uuid)
    raise "Case creation failed: #{created.inspect}" unless created.created?

    previous = nil
    thread.fetch("turns").map.with_index(1) do |recorded, index|
      @current = captures.fetch(recorded.fetch("field_turn_id"), [])
      row = run_turn(directory.join("#{name}-#{index}"), user, created.field_case, name, recorded.fetch("message"), index,
                     scenario.fetch(:turns).fetch(index, {}), previous)
      previous = row["published"]
      row
    end
  end

  def run_turn(folder, user, kase, name, message, index, expected, previous = nil)
    login_as(user, scope: :user)
    browser = ActionDispatch::Integration::Session.new(Rails.application)
    browser.host = TECHNICIAN_HOSTS.fetch(TECHNICIAN)
    text = message.is_a?(Hash) ? message["text"] : message.to_s
    events = Rag::ValidationCapture.capture do
      browser.post("/rag/ask", params: { field_case_id: kase.id, client_submission_id: SecureRandom.uuid, question: text }, as: :json)
    end
    turn = kase.field_turns.order(:sequence).last
    FieldIdentityReplay.write_json(folder, "capture", Rag::ValidationCapture.export_capture(events, folder, run_id: turn.correlation_id))
    answer = turn.response.to_h["published_text"].to_s
    spoken = turn.response.to_h["spoken"].to_s
    checks = turn_checks(answer, spoken, expected, previous)
    # The generator reads its own earlier answers of the case.
    if expected[:no_restate]
      converse = events.reverse.find { |event| event["kind"] == "converse" }
      checks["remembers_answers"] = Array(converse&.dig("messages")).any? { |message| (message["role"] || message[:role]).to_s == "assistant" }
    end
    {
      "scenario" => name, "turn" => index, "message" => text, "published" => answer, "spoken" => spoken,
      "checks" => checks, "passed" => browser.response.status == 200 && turn.status == "completed" && checks.values.all?
    }
  end

  def closing_question(text)
    text.to_s.scan(/¿[^?]*\?/).last&.squish
  end

  def turn_checks(answer, spoken, expected, previous = nil)
    checks = {
      "no_filler" => !answer.match?(FILLER),
      "voice_no_filler" => !spoken.match?(FILLER),
      "no_source_jargon" => !answer.match?(SOURCE_JARGON)
    }
    checks["names_solutions"] = expected[:names].all? { |part| answer.match?(part) } if expected[:names]
    if expected[:recommends]
      checks["says_manual_solution"] = answer.match?(/soluci[oó]n|el manual (?:recomienda|indica|menciona)/i)
      checks["voice_says_solutions"] = expected[:names].all? { |part| spoken.match?(part) }
    end
    # The technician asked how to do the check: the answer says how, beyond
    # asking the same question again.
    checks["explains_how"] = answer.sub(/¿[^?]*\?/, "").split.size >= 20 if expected[:explains]
    # The technician answered the question: the next one asks something else.
    checks["new_question"] = closing_question(answer) != closing_question(previous) if expected[:new_question]
    # The definition and the list of solutions were already published.
    checks["no_restate"] = !answer.match?(/soluciones que recomienda el manual son/i) if expected[:no_restate]
    checks["asks"] = closing_question(answer).present? if expected[:asks]
    checks
  end
end
