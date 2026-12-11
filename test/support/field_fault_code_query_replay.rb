# frozen_string_literal: true

require_relative "field_identity_replay"
require "warden/test/helpers"

# The search a fault-code turn sends to Retrieve. The technician's messages
# are the pilot's production turns of 2026-12-10 (cases 84-87), where the
# interpreter's search added category words ("variador", "código de falla")
# and the code row was missing from the results. Live Haiku interpretation and
# generation through the field-case HTTP route; Retrieve is a synthetic
# response that records each query and returns the code's row as indexed in
# the pilot. Whether each recorded query ranks that row in the real index is
# measured separately, read-only, against the production knowledge base.
module FieldFaultCodeQueryReplay
  EQUIPMENT = {
    "BL6" => { title: "Codigos de Error BL6", page: 1, brands: [],
               text: "| Código | Causa | Solución |\n| Er2 | Fallas de serie de las puertas: circuito abierto en el funcionamiento " \
                     "del elevador | Verifique las condiciones de trabajo de la paleta de la puerta y el circuito de enclavamiento de la puerta |" },
    "NICE3000New" => { title: "Monarch nice 3000 fallas-1", page: 19, brands: [ "Monarch" ],
                       text: "**Err48 — Fallo de apertura de puerta** | Nivel: 5A\nCausa: Las veces consecutivas que la puerta no se " \
                             "abre superan el valor de Fb-09.\nSolución: 1. Verifique si la máquina de puerta funciona normalmente. " \
                             "2. Verifique si el CTB está defectuoso. 3. Verifique si la señal de límite de apertura de puerta es normal." },
    "V3F16L" => { title: "V3F16L Drive Fault Codes", page: 449, brands: [ "KONE" ],
                  text: "### Fault 102 — Drive Overcurrent\n| 2001 | Peak value over limit | Overcurrent | By hw | Stops immediately | — | — |\n" \
                        "| 2002 | Over current | Short circuit in motor terminals | By hw | Stops immediately | — | — |" },
    "MCP7" => { title: "MCP7 Lista de Erros e Advertências", page: 1, brands: [ "Thyssen" ],
                text: "| Código | Tipo | Descrição | Grupo |\n| E043 | Erro | Falha no circuito de segurança da casa de máquinas | AC2 |" }
  }.freeze
  # [messages], code, designator, words the code turn must not search with.
  SCENARIOS = {
    "bl6" => { turns: [ "Estoy viendo un BL6. El Er2" ], code: "Er2", designator: "BL6" },
    "nice" => { turns: [ "Tengo un NICE3000New que marca el error 48. La puerta intenta abrir." ], code: "48",
                designator: "NICE3000New", observed: "puerta intenta abrir" },
    "v3f_kone" => { turns: [ "El variador V3F16L muestra 102", "Es un equipo Kone." ], code: "102", designator: "V3F16L" },
    "v3f_kone_typo" => { turns: [ "El variador V3F16L muestra 102", "es un equiop Kone" ], code: "102", designator: "V3F16L" },
    "mcp7" => { turns: [ "Estyo con un TKE y veo el codigo  E043 en una MCP7" ], code: "E043", designator: "MCP7" },
    "mcp7_thyssen" => { turns: [ "Estyo con un TKE y veo el codigo  E043 en una MCP7", "es un equipo Thyssen" ], code: "E043",
                        designator: "MCP7" },
    # Saying what the label is searches the stored code again.
    "mcp7_error" => { turns: [ "Estyo con un TKE y veo el codigo  E043 en una MCP7", "es un errro" ], code: "E043",
                      designator: "MCP7", clarifies: true },
    # A question about a component keeps the interpreter's search.
    "bl6_where" => { turns: [ "Estoy viendo un BL6. El Er2", "¿Dónde se identifica El contacto de la puerta de piso del BL6. ?" ],
                     code: "Er2", designator: "BL6", component: /contacto/i }
  }.freeze
  NOISE = /\b(?:variador|c[oó]digo|falla)\b/i
  # The shape of the published answer for the same pilot turns, plus the two
  # follow-ups the pilot sent on 2026-12-10 (a question about the history and
  # a mixed turn with a real finding). Every document matches the designator
  # the technician reported. row: the parts of the code row the first answer
  # names; terms: the row abbreviations it explains, with words a valid
  # explanation uses.
  BL6_ROW = { row: [ /paleta/i, /enclavamiento/i ] }.freeze
  PRESENTATION_SCENARIOS = {
    "bl6" => SCENARIOS.fetch("bl6").merge(BL6_ROW),
    "nice" => SCENARIOS.fetch("nice").merge(row: [ /m[aá]quina de puerta/i, /CTB/, /l[ií]mite de apertura/i ],
                                             terms: { "CTB" => /tarjeta|placa|cabina/i }),
    "v3f_kone" => SCENARIOS.fetch("v3f_kone").merge(row: [ /2001/, /2002/ ]),
    "mcp7_thyssen" => SCENARIOS.fetch("mcp7_thyssen"),
    "bl6_history" => { turns: [ "Estoy viendo un BL6. El Er2",
                                "El historial muestra Er2 dos veces en el piso 3. ¿Qué significa que el circuito esté abierto?" ],
                       code: "Er2", designator: "BL6", followup: true, **BL6_ROW },
    "bl6_result" => { turns: [ "Estoy viendo un BL6. El Er2",
                               "Revisé la paleta de la puerta del piso 3 y está bien. ¿El Er2 puede venir del enclavamiento?" ],
                      code: "Er2", designator: "BL6", followup: true, **BL6_ROW }
  }.freeze
  NOTICE = I18n.t("rag.controller_reference_boundary", locale: :es)
  # A line that opens with a section label, or a sentence announcing theory.
  LABEL_LINE = /^\s*(?:\*\*)?(?:Comprobaci[oó]n|Recomendaci[oó]n|Teor[ií]a general)(?:\*\*)?\s*:/i
  THEORY_LABEL = /teor[ií]a general/i
  # A quote already published in the case is not quoted again.
  QUOTE = /«([^»]{25,})»/

  extend Warden::Test::Helpers
  module_function

  def run(directory, scenarios: SCENARIOS, presentation: false)
    @presentation = presentation
    @scenarios = scenarios
    FileUtils.mkdir_p(directory.parent)
    Dir.mkdir(directory)
    rows = nil
    raise "Requires the local test database" unless ActiveRecord::Base.connection_db_config.database == "smart_deal_test" &&
      %w[localhost 127.0.0.1 ::1].include?(ActiveRecord::Base.connection_db_config.configuration_hash[:host])

    ActiveRecord::Base.transaction do
      account = Account.find_or_create_by!(slug: "danebo-legacy")
      user = User.create!(account: account, email: "replay-#{SecureRandom.hex(8)}@example.test", password: SecureRandom.hex(20))
      documents = EQUIPMENT.to_h do |designator, entry|
        [ designator, KbDocument.create!(account:, s3_key: source(designator), display_name: entry[:title], document_uid: SecureRandom.uuid) ]
      end
      @queries = []
      install_retrieve_fixture(account)
      Warden.test_mode!
      selected = ENV["FAULT_CODE_QUERY_SCENARIOS"].to_s.split(",").map(&:strip).presence
      rows = Rag::DocumentIdentityCatalog.with_catalog(catalog(account, documents)) do
        @scenarios.select { |name, _| selected.nil? || selected.include?(name) }.flat_map do |name, scenario|
          kase = open_case(user, account)
          published = []
          scenario[:turns].map.with_index(1) do |message, index|
            run_turn(directory.join("#{name}-#{index}"), user, kase, name, scenario, message, index, published).tap do |row|
              published << row.fetch("published")
            end
          end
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

  def source(designator)
    "s3://#{KbDocument::KB_BUCKET}/replay/#{designator}.pdf"
  end

  # Each designator untyped, with a brand the production catalog gives that
  # designator and its title-page evidence (config/document_identities.yml).
  def catalog(account, documents)
    Rag::DocumentIdentityCatalog.new({ "documents" => documents.map do |designator, document|
      { "account_id" => account.id.to_s, "document_id" => document.document_uid, "s3_key" => document.s3_key,
        "display_name" => document.display_name, "brands" => EQUIPMENT.fetch(designator)[:brands],
        "designators" => [ designator ], "generic" => false,
        "confirmed" => true, "evidence_page" => 1, "evidence_text" => EQUIPMENT.fetch(designator)[:title].upcase,
        "role" => "component" }
    end })
  end

  def install_retrieve_fixture(account)
    queries = @queries
    Aws.config[:bedrockagentruntime] = {
      stub_responses: { retrieve: lambda { |context|
        query = context.params.dig(:retrieval_query, :text).to_s
        queries << query
        results = EQUIPMENT.filter_map do |designator, entry|
          next unless query.downcase.include?(designator.downcase)

          { content: { text: entry[:text] }, location: { type: "S3", s3_location: { uri: source(designator) } },
            metadata: { "account_id" => account.id.to_s, "canonical_name" => entry[:title],
                        "original_filename" => "#{designator}.pdf", "original_source_uri" => source(designator),
                        "page_number" => entry[:page] }, score: 0.8 }
        end
        { retrieval_results: results }
      } }
    }
  end

  def open_case(user, account)
    created = FieldCases::Create.call(account:, user:, creation_key: SecureRandom.uuid)
    raise "Case creation failed: #{created.inspect}" unless created.created?

    created.field_case
  end

  def run_turn(folder, user, kase, name, scenario, message, index, earlier = [])
    before = @queries.size
    login_as(user, scope: :user)
    browser = ActionDispatch::Integration::Session.new(Rails.application)
    events = Rag::ValidationCapture.capture do
      browser.post("/rag/ask", params: { field_case_id: kase.id, client_submission_id: SecureRandom.uuid, question: message }, as: :json)
    end
    turn = kase.field_turns.order(:sequence).last
    FieldIdentityReplay.write_json(folder, "capture", Rag::ValidationCapture.export_capture(events, folder, run_id: turn.correlation_id))
    FieldIdentityReplay.write_json(folder, "reloaded_state", kase.reload.technical_state)
    searched = @queries.drop(before)
    query = searched.first.to_s
    answer = turn.response.to_h["published_text"].to_s
    raw = events.reverse.find { |event| event["kind"] == "interpreter_raw" }&.dig("tool_input")
    last = index == scenario[:turns].size
    # A follow-up answers what is new; it need not name the code again.
    # The code counts as answered once an answer of this case explained it:
    # the pilot asked not to recap what the technician can reread.
    answered_code = [ answer, *earlier ].any? { |text| text.include?(scenario[:code]) || text.include?(scenario[:code].upcase) }
    checks = if scenario[:followup] && index > 1
      { "answered" => answer.present? && !answer.start_with?("No pude preparar") }
    elsif scenario[:component] && last
      { "searched_component" => query.match?(scenario[:component]) }
    elsif scenario[:clarifies] && last
      { "searched_code" => query.include?(scenario[:code]), "not_meta" => raw&.dig("move") != "meta",
        "code_answered" => answered_code }
    else
      code_query = /(?<![[:alnum:]])error #{Regexp.escape(scenario[:code])}(?![[:alnum:]])/i
      { "code_query" => query.match?(code_query), "designator" => query.include?(scenario[:designator]),
        "no_category_words" => !query.match?(NOISE),
        "observed" => scenario[:observed].nil? || index > 1 || query.include?(scenario[:observed]),
        "code_answered" => answered_code }
    end
    checks["searched"] = searched.any?
    checks.merge!(presentation_checks(answer, earlier)) if @presentation
    checks.merge!(row_checks(answer, scenario)) if @presentation && index == 1
    {
      "scenario" => name, "turn" => index, "message" => message, "http_status" => browser.response.status,
      "turn_status" => turn.status, "raw_move" => raw&.dig("move"), "interpreter_search" => raw&.dig("search"),
      "code_focus" => raw&.dig("code_focus"), "identities" => raw&.dig("identities"),
      "retrieval_trigger" => events.find { |event| event["kind"] == "fault_code_retrieval" }&.dig("trigger"),
      "queries" => searched, "published" => answer, "checks" => checks,
      "passed" => browser.response.status == 200 && turn.status == "completed" && checks.values.all?
    }
  end

  # The first answer to a code names every part of its row and explains the
  # row's abbreviations in the sentence that names them or the next one.
  def row_checks(answer, scenario)
    sentences = answer.split(/(?<=[.!?])\s+/)
    explained = Array(scenario[:terms]).all? do |term, words|
      at = sentences.index { |sentence| sentence.include?(term) }
      at && sentences[at, 2].join(" ").match?(words)
    end
    { "whole_row" => Array(scenario[:row]).all? { |part| answer.match?(part) }, "terms_explained" => explained }
  end

  # One answer in plain prose: no section labels, no applicability footer for
  # the manual of the equipment the technician named, and no quote the case
  # already published.
  def presentation_checks(answer, earlier)
    quoted = earlier.flat_map { |text| text.scan(QUOTE).flatten.map(&:squish) }
    repeated = answer.scan(QUOTE).flatten.map(&:squish) & quoted
    { "no_labels" => !answer.match?(LABEL_LINE) && !answer.match?(THEORY_LABEL),
      "no_notice" => answer.exclude?(NOTICE),
      "no_repeated_quote" => repeated.empty? }
  end
end
