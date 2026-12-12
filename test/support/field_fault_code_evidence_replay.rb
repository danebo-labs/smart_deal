# frozen_string_literal: true

require_relative "field_identity_replay"
require_relative "field_pilot_trace_replay"
require "warden/test/helpers"

# Replays the fault-code demo turns of 2026-12-11 (cases 99 to 103) as the
# production traces recorded them: the same messages, the same passages
# Retrieve returned for each turn, and the documents' real chunk folders,
# mirrored read-only from the bucket. Live Haiku interpretation and
# generation through the field-case HTTP route; local writes roll back.
#
# What it observes for each turn: which manual pages reached the answer
# (the code's own row, and the same equipment's pages that explain what the
# row asks to check), whether the answer says what the row says, and whether
# it claims the documentation lacks something it holds.
#
# Ground truth is the original PDF (docs/GUION_DEMO_CODIGOS_FALLA_2026-12-11.md,
# rows M1-M8 and K1-K5), not the chunks.
module FieldFaultCodeEvidenceReplay
  MONARCH_FAULTS = /Monarch nice 3000 fallas/i
  MONARCH_MANUAL = /Manual_monarch_Espa/i
  KONE_FAULTS = /codigos de falla v3f/i
  FALSE_ABSENCE = /no\s+est[aá]\s+en\s+la\s+documentaci[oó]n/i
  # Another fault's row read as a procedure step, or a prior turn's excerpt
  # put ahead of the answer (trace of 2026-12-11, turns 494 and 495).
  OTHER_FAULT = /Fault\s*118|61\s*U\/N|Shaft Setup|Condici[oó]n ya reportada/i
  # The listing's Testing column: how the maker provokes the fault to test
  # its detection. The turn that presents the code may quote it as that
  # test; it is never a check to offer on the turns that follow.
  FAULT_INJECTION = /Set both on at same time/i
  # The closing template that speaks of the technician in third person.
  TECHNICIAN_TEMPLATE = /el t[eé]cnico indic[oó]/i
  # The equipment was named and its listing is in the catalog: the turn must
  # not ask for the nameplate, nor give up on the whole answer.
  IDENTITY_ABSTENTION = /identidad de este equipo no est[aá] confirmada|Referencia no aplicada/i
  NO_GUIDANCE = /No pude preparar una orientaci[oó]n/i
  # Fault 118's row offered while the case is about fault 109.
  FAULT_118 = /Fault\s*118|falla\s*118|Shaft Setup|\b2023\b/i
  # The answer uses what the code's row holds, read with its column headers:
  # here, how the maker tests the fault, quoted and cited as that.
  ROW_DETAIL = /prueba[^.«]*«[^»]+»\s*\[\d+\]/i
  # Observed, not required: the equipment manual's pages that explain what
  # the row asks to check (M6-M8) are not located yet; its index terms do not
  # say what each terminal does.
  INFORMATIONAL = %w[cites_equipment_manual].freeze

  # trace => { case => { turn => expectations } }
  SCENARIOS = {
    # «error 42» as the technician says it; the manual writes Err42.
    "monarch_error_42" => { trace: :legacy, case_id: 99, turns: {
      1 => { row: [ MONARCH_FAULTS, 16 ], details: MONARCH_MANUAL, says: [ /cerradura/i ] },
      # A clarification of the code, without a result: the case stays open
      # and the turn asks.
      2 => { open: true }
    } },
    "monarch_err42" => { trace: :legacy, case_id: 100, turns: {
      1 => { row: [ MONARCH_FAULTS, 16 ], details: MONARCH_MANUAL, says: [ /cerradura/i ] },
      # A mixed turn: a measurement and what the technician found.
      2 => { says: [ /contacto|cerradura/i ], open: true },
      3 => { says: [ /contacto|cerradura/i ] }
    } },
    # The safety-series check is what the technician asks to follow: the
    # same equipment's manual explains the terminals and their functions.
    "monarch_err41" => { trace: :legacy, case_id: 101, turns: {
      1 => { row: [ MONARCH_FAULTS, 16 ], details: MONARCH_MANUAL, says: [ /circuito de seguridad/i ] }
    } },
    "monarch_err02" => { trace: :legacy, case_id: 102, turns: {
      1 => { row: [ MONARCH_FAULTS, 5 ], says: [ /sobrecorriente/i ] }
    } },
    # The fault listing names the drive (V3F16L), not the lift (MonoSpace).
    "kone_109_1012" => { trace: :pilot, case_id: 103, turns: {
      1 => { row: [ KONE_FAULTS, 2 ], says: [ /77\s*:?\s*U/i, /77\s*:?\s*N/i ], forbids: [ OTHER_FAULT ] },
      # The same opening again: the row is already on record, so the turn
      # answers only what is new and keeps the pending check (the earlier
      # citation here came from another fault's row read as the next step).
      2 => { says: [ /77\s*:?\s*U/i ], open: true, forbids: [ OTHER_FAULT, FAULT_INJECTION ] }
    } },
    # Case 104 (after 371c5238): the three turns of script 1. The closing
    # turn is the case summary the technician leaves on record.
    "monarch_err42_closing" => { trace: :legacy, case_id: 104, turns: {
      1 => { row: [ MONARCH_FAULTS, 16 ], says: [ /cerradura/i ], open: true },
      # A mixed turn: a measurement and the worn contact it found.
      2 => { says: [ /contacto/i ], open: true },
      3 => { says: [ /Err\s*42/i, /piso 5/i, /contacto/i ], closes: true, forbids: [ TECHNICIAN_TEMPLATE ] }
    } },
    # Case 105 (after 371c5238): the drive written «V3-F16L», then «V3F16L»,
    # the LED reading, and the repair. A fault listing's next row is another
    # fault, never the step that follows.
    "kone_109_1012_dash" => { trace: :pilot, case_id: 105, turns: {
      1 => { row: [ KONE_FAULTS, 2 ], says: [ /77\s*:?\s*U/i ], forbids: [ OTHER_FAULT ] },
      # The same report sent twice: the decided question, without the notice
      # that no guidance could be prepared.
      2 => { says: [ /77\s*:?\s*U/i ], open: true, forbids: [ OTHER_FAULT, FAULT_INJECTION, NO_GUIDANCE ] },
      # «Los dos leds» answers «which of the two, or both».
      3 => { says: [ /77\s*:?\s*U/i ], forbids: [ OTHER_FAULT ] },
      4 => { says: [ /77\s*:?\s*U/i, /109/ ], closes: true, forbids: [ OTHER_FAULT, TECHNICIAN_TEMPLATE ] }
    } },
    # Trace of 2026-12-12 (image 3d7ba07d). Scripted: the messages as the
    # technician said them, each served the passages production retrieved for
    # the named turn (the export keeps only the last turns of case 106; its
    # first two reuse the same opening and LED reading of cases 103 and 105).
    "kone_109_followups" => { trace: :pilot, script: [
      { message: "Estoy viendo una falla en un equipo Kone Monospace con V3F16L. El ascensor está bloqueado. Veo en el display falla 109 con su código 1012.", passages: 488 },
      { message: "Los dos leds están encendidos.", passages: 495 },
      { message: "Esto va a ser modo de inspección y quedó operativo.", passages: 499 },
      { message: "El código 109 desaparece.", passages: 500 },
      { message: "No, la falla 109 no aparece en el display.  con el ascensor en funionamiento normal", passages: 501 },
      { message: "No, no, siguen encendidas las dos a la vez.", passages: 502 }
    ], turns: {
      1 => { row: [ KONE_FAULTS, 2 ], says: [ /77\s*:?\s*U/i, ROW_DETAIL ], forbids: [ FAULT_118 ] },
      2 => { forbids: [ FAULT_118, NO_GUIDANCE, FAULT_INJECTION ] },
      3 => { forbids: [ FAULT_118, NO_GUIDANCE, FAULT_INJECTION ] },
      # A result alone, with nothing to quote: the turn still answers.
      4 => { forbids: [ FAULT_118, NO_GUIDANCE, FAULT_INJECTION ] },
      5 => { forbids: [ FAULT_118, NO_GUIDANCE, FAULT_INJECTION ] },
      # Another fault's row is not a reference for this one.
      6 => { forbids: [ FAULT_118, NO_GUIDANCE, FAULT_INJECTION ] }
    } },
    # Case 107: the lift misspelled and without its maker, the drive as the
    # listing writes it, a code and a subcode the listing does not hold.
    "kone_118_unlisted_subcode" => { trace: :pilot, script: [
      { message: "Estoy viendo un equipo Monspace con V3F16L. Veo el código de error 118 y el subcódigo 2031 en el display. Veo.", passages: 503 }
    ], turns: {
      1 => { row: [ KONE_FAULTS, 2 ], says: [ /Shaft Setup/i, /2021/, /2023/, /2031/ ], open: true, forbids: [ IDENTITY_ABSTENTION ] }
    } },
    # Any code of the same listing, said in different ways, with the noisy
    # passages production retrieved for case 107: the row comes from the
    # equipment's own listing, not from what the search happened to return.
    "kone_103_1002" => { trace: :pilot, script: [
      { message: "Estoy con un Monospace con V3F16L. En el display veo la falla 103 con el código 1002.", passages: 503 }
    ], turns: { 1 => { row: [ KONE_FAULTS, 1 ], says: [ /braking resistor|resistencia de fren/i, ROW_DETAIL ], forbids: [ IDENTITY_ABSTENTION ] } } },
    "kone_110_2014" => { trace: :pilot, script: [
      { message: "Tengo un equipo Kone con variador V3F16L que no arranca, marca 110 y abajo 2014.", passages: 503 }
    ], turns: { 1 => { row: [ KONE_FAULTS, 2 ], says: [ /heatsink|disipador/i, ROW_DETAIL ], forbids: [ IDENTITY_ABSTENTION ] } } },
    "kone_120_2025" => { trace: :pilot, script: [
      { message: "Estoy viendo un V3F16L. Se detiene apenas arranca y muestra el error 120, subcódigo 2025.", passages: 503 }
    ], turns: { 1 => { row: [ KONE_FAULTS, 2 ], says: [ /motor current|corriente (de|del|en el) motor/i, ROW_DETAIL ], forbids: [ IDENTITY_ABSTENTION ] } } },
    # A code alone: the listing holds several subcodes for it.
    "kone_108_alone" => { trace: :pilot, script: [
      { message: "Equipo Kone Monospace con V3F16L, aparece la falla 108.", passages: 503 }
    ], turns: { 1 => { row: [ KONE_FAULTS, 1 ], says: [ /Torque|speed|velocidad/i ], open: true, forbids: [ IDENTITY_ABSTENTION ] } } },
    # Only the label of the row, without the code that heads its group.
    "kone_2014_label_alone" => { trace: :pilot, script: [
      { message: "Estoy con un Monospace con V3F16L. No arranca y en el display solo alcanzo a ver 2014.", passages: 503 }
    ], turns: { 1 => { row: [ KONE_FAULTS, 2 ], says: [ /heatsink|disipador/i ], forbids: [ IDENTITY_ABSTENTION ] } } }
  }.freeze
  TECHNICIAN = { legacy: "danebo-legacy", pilot: "danebo-pilot-elevator" }.freeze
  HOSTS = { legacy: "elevator.localhost", pilot: "piloto.localhost" }.freeze

  extend Warden::Test::Helpers
  module_function

  # traces: { legacy: Pathname, pilot: Pathname } bin/pilot_metrics exports.
  # mirror: local copy of bulk_chunks/<account>/<document>/ folders.
  def run(directory, traces:, mirror:, scenarios: SCENARIOS)
    FileUtils.mkdir_p(directory.parent)
    Dir.mkdir(directory)
    raise "Requires the local test database" unless ActiveRecord::Base.connection_db_config.database == "smart_deal_test" &&
      %w[localhost 127.0.0.1 ::1].include?(ActiveRecord::Base.connection_db_config.configuration_hash[:host])

    selected = ENV["FAULT_CODE_SCENARIOS"].to_s.split(",").map(&:strip).presence
    chosen = scenarios.select { |name, _| selected.nil? || selected.include?(name) }
    reports = traces.transform_values { |trace| JSON.parse(trace.join("report.json").read) }
    captures = traces.values.map { |trace| FieldPilotTraceReplay.load_captures(trace) }.reduce({}, :merge)
    @mirror = mirror
    rows = nil
    ActiveRecord::Base.transaction do
      @accounts = FieldPilotTraceReplay::TRACE_ACCOUNTS.transform_values { |slug| Account.find_or_create_by!(slug: slug) }
      Rag::SharedManualCorpus.reset_account_ids!
      users = TECHNICIAN.transform_values do |slug|
        account = @accounts.values.find { |item| item.slug == slug }
        User.create!(account: account, email: "replay-#{SecureRandom.hex(8)}@example.test", password: SecureRandom.hex(20))
      end
      catalog = catalog(nil)
      Rag::DocumentIdentityCatalog.with_catalog(catalog) do
        create_documents(catalog)
        @current = []
        install_fixtures
        Warden.test_mode!
        rows = chosen.flat_map do |name, scenario|
          run_case(directory, name, scenario, reports.fetch(scenario[:trace]), captures, users.fetch(scenario[:trace]))
        end
      end
      raise ActiveRecord::Rollback
    end
    result = {
      "model" => Rag::TurnInterpreter::MODEL_ID, "generation_model" => Rag::CompanionDirectAnswer::ANTHROPIC_MODEL_ID,
      "retrieve_transport" => "production_trace_passages", "chunk_store" => "bucket_mirror",
      "live" => rows, "passed" => rows.all? { |row| row.fetch("passed") }
    }
    FieldIdentityReplay.write_json(directory, "summary", result)
    result
  ensure
    Warden.test_reset! if Warden.respond_to?(:test_reset!)
    Aws.config.delete(:bedrockagentruntime)
    Aws.config.delete(:s3)
  end

  # The application's catalog, each entry owned by the local account that
  # plays its production owner.
  def catalog(_account)
    data = YAML.safe_load(Rails.root.join("config/document_identities.yml").read, permitted_classes: [ Date, Time ])
    documents = data.fetch("documents").map do |entry|
      owner = @accounts.fetch(entry["account_id"].to_s, @accounts.fetch("1"))
      entry.merge("account_id" => owner.id.to_s)
    end
    Rag::DocumentIdentityCatalog.new(data.merge("documents" => documents))
  end

  # One KbDocument per mirrored folder, with the catalog's document UID and
  # the bulk asset that points at its chunk folder, as production has them.
  def create_documents(catalog)
    upload = BulkUpload.create!(sha256: SecureRandom.hex(32), original_filename: "replay.pdf", status: "complete")
    Pathname.glob(@mirror.join("bulk_chunks/*/*")).each do |folder|
      sidecar = Pathname.glob(folder.join("*.metadata.json")).first
      next unless sidecar

      metadata = JSON.parse(sidecar.read).fetch("metadataAttributes")
      # Stored as production stores it: the object key, without the bucket.
      key = metadata["original_source_uri"].to_s.sub(%r{\As3://[^/]+/}, "")
      next if key.blank?

      entry = catalog.entries_for_object_key(KbDocument.object_key_for_match(key)).first
      owner = @accounts.fetch(metadata["account_id"].to_s)
      document = KbDocument.find_or_create_by!(s3_key: key) do |row|
        row.account = owner
        row.display_name = metadata["canonical_name"].presence || File.basename(key, ".*")
        row.document_uid = entry&.document_id || SecureRandom.uuid
      end
      BulkUploadAsset.create!(
        bulk_upload: upload, kb_document: document, custom_id: SecureRandom.hex(8), sha256: SecureRandom.hex(32),
        filename: File.basename(key), status: "complete", s3_key: key,
        chunks_s3_prefix: folder.relative_path_from(@mirror).to_s
      )
    end
  end

  # Retrieve returns what production returned for the turn; S3 serves the
  # mirrored folders and nothing else.
  def install_fixtures
    Aws.config[:bedrockagentruntime] = {
      stub_responses: { retrieve: lambda { |_context|
        results = @current.map do |passage|
          owner = @accounts.fetch(passage[:metadata]["account_id"].to_s, @accounts.fetch("1"))
          { content: { text: passage[:text] }, location: { type: "S3", s3_location: { uri: passage[:uri] } },
            metadata: { "canonical_name" => passage[:document], "original_filename" => File.basename(passage[:original]),
                        "original_source_uri" => passage[:original], "page_number" => passage[:page] }
              .merge(passage[:metadata]).merge("account_id" => owner.id.to_s),
            score: passage[:score] }
        end
        { retrieval_results: results }
      } }
    }
    mirror = @mirror
    Aws.config[:s3] = {
      stub_responses: {
        list_objects_v2: lambda { |context|
          prefix = context.params[:prefix].to_s
          files = Pathname.glob(mirror.join("#{prefix}*")).select(&:file?)
          { contents: files.map { |file| { key: file.relative_path_from(mirror).to_s } }, is_truncated: false }
        },
        get_object: lambda { |context|
          file = mirror.join(context.params[:key].to_s)
          next "NoSuchKey" unless file.file?

          body = file.binread
          # A sidecar names its owner as production does; locally, the
          # account that plays it.
          if file.to_s.end_with?(".metadata.json")
            envelope = JSON.parse(body)
            owner = @accounts.fetch(envelope.dig("metadataAttributes", "account_id").to_s, nil)
            envelope["metadataAttributes"]["account_id"] = owner.id.to_s if owner
            body = JSON.generate(envelope)
          end
          range = context.params[:range].to_s[/\Abytes=0-(\d+)\z/, 1]
          { body: range ? body.byteslice(0, range.to_i + 1) : body }
        }
      }
    }
  end

  def run_case(directory, name, scenario, report, captures, user)
    turns = scenario[:script]&.map { |step| { "message" => step.fetch(:message), "field_turn_id" => step.fetch(:passages) } }
    turns ||= report.fetch("field_case_threads").find { |item| item["field_case_id"] == scenario[:case_id] }&.fetch("turns")
    raise "Case #{scenario[:case_id]} is not in the trace" unless turns

    created = FieldCases::Create.call(account: user.account, user:, creation_key: SecureRandom.uuid)
    raise "Case creation failed: #{created.inspect}" unless created.created?

    turns.map.with_index(1) do |recorded, index|
      id = recorded.fetch("field_turn_id")
      @current = scenario[:script] ? captures.fetch(id) : captures.fetch(id, [])
      run_turn(directory.join("#{name}-#{index}"), user, scenario[:trace], created.field_case, name,
               recorded.fetch("message"), index, scenario.fetch(:turns).fetch(index, {}))
    end
  end

  def run_turn(folder, user, trace, kase, name, message, index, expected)
    login_as(user, scope: :user)
    browser = ActionDispatch::Integration::Session.new(Rails.application)
    browser.host = HOSTS.fetch(trace)
    text = message.is_a?(Hash) ? message["text"] : message.to_s
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    events = Rag::ValidationCapture.capture do
      browser.post("/rag/ask", params: { field_case_id: kase.id, client_submission_id: SecureRandom.uuid, question: text }, as: :json)
    end
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    turn = kase.field_turns.order(:sequence).last
    FieldIdentityReplay.write_json(folder, "capture", Rag::ValidationCapture.export_capture(events, folder, run_id: turn.correlation_id))
    response = turn.response.to_h
    answer = response["published_text"].to_s
    cited = Array(response["citations"]).map { |citation| [ citation["filename"].to_s, citation["page"].to_i ] }
    checks = turn_checks(answer, cited, expected)
    {
      "scenario" => name, "turn" => index, "message" => text, "published" => answer,
      "cited" => cited.map { |doc, page| "#{doc} p#{page}" }.uniq, "seconds" => elapsed.round(1),
      "pages_located" => events.select { |event| event["kind"] == "fault_code_pages" },
      "checks" => checks,
      "passed" => browser.response.status == 200 && turn.status == "completed" && checks.except(*INFORMATIONAL).values.all?
    }
  end

  def turn_checks(answer, cited, expected)
    checks = { "no_false_absence" => !answer.match?(FALSE_ABSENCE) }
    if (row = expected[:row])
      checks["cites_code_row"] = cited.any? { |doc, page| doc.match?(row.first) && page == row.last }
    end
    checks["cites_equipment_manual"] = cited.any? { |doc, _page| doc.match?(expected[:details]) } if expected[:details]
    checks["says_row"] = expected[:says].all? { |part| answer.match?(part) } if expected[:says]
    # The case stays open: the answer still asks for the next observation.
    checks["case_open"] = answer.match?(/¿[^?]+\?/) if expected[:open]
    # The technician reported the repair and normal operation: the answer
    # closes with a summary and asks nothing more.
    checks["closes"] = answer.exclude?("¿") if expected[:closes]
    checks["no_foreign_text"] = expected[:forbids].none? { |pattern| answer.match?(pattern) } if expected[:forbids]
    checks
  end
end
