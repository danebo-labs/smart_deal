# frozen_string_literal: true

require "test_helper"

# Pilot production turns of 2026-12-10 (cases 84-87): the interpreter's search
# added category words ("variador", "código de falla") and the code row of an
# indexed fault list was missing from the results. Read-only probes against
# the production index ranked the row first or second for "V3F16L error 102",
# "MCP7 error E043", "BL6 error Er2" and "NICE3000New error 48 La puerta
# intenta abrir", and missed it for the searches the turns had sent.
class Rag::FaultCodeRetrievalTest < ActiveSupport::TestCase
  Diagnosis = Struct.new(:search, :focus) do
    def code_focus?
      focus == true
    end
  end
  LIMIT = Rag::FollowupQueryRewriter::MAX_COMPOSED_CHARS

  setup { @now = Time.zone.parse("2026-12-10 23:13:59 UTC") }

  test "a turn that reports a code searches its equipment, error and the code without category words" do
    episode = report("El variador V3F16L muestra 102", code: "102", identifiers: [ "V3F16L" ])

    search = Rag::FaultCodeRetrieval.call(episode, correlation_id: "query:report", limit: LIMIT)

    assert_equal "V3F16L error 102", search.query
    assert_equal "code_reported_this_turn", search.trigger
  end

  test "what the technician observed with the code joins the search and the stored error word is not repeated" do
    episode = report("Tengo un NICE3000New que marca el error 48.", code: "error 48", identifiers: [ "NICE3000New" ])
    episode.append_observation!("La puerta intenta abrir.", correlation_id: "query:report")

    query = Rag::FaultCodeRetrieval.call(episode, correlation_id: "query:report", limit: LIMIT).query

    assert_equal "NICE3000New error 48 La puerta intenta abrir.", query
  end

  test "a later turn the interpreter marks as about the code adds the manufacturer it named" do
    episode = report("El variador V3F16L muestra 102", code: "102", identifiers: [ "V3F16L" ])
    episode.write_fact!("manufacturer", status: "known", value: "KONE", source: "user", correlation_id: "query:kone", at: @now.iso8601)

    search = Rag::FaultCodeRetrieval.call(episode, correlation_id: "query:kone", limit: LIMIT, focus: true)

    assert_equal "KONE V3F16L error 102", search.query
    assert_equal "interpreter_code_focus", search.trigger
  end

  test "a later turn about a component keeps its own search" do
    episode = report("Estoy viendo un BL6. El Er2", code: "Er2", identifiers: [ "BL6" ])
    episode.write_fact!("manufacturer", status: "known", value: "YIDA", source: "user", correlation_id: "query:where", at: @now.iso8601)

    assert_nil Rag::FaultCodeRetrieval.call(episode, correlation_id: "query:where", limit: LIMIT)
  end

  test "the text turn uses the code search and records its trigger" do
    episode = report("Estyo con un TKE y veo el codigo E043 en una MCP7", code: "E043", identifiers: [])
    episode.write_fact!("controller", status: "known", value: "MCP7", source: "user", correlation_id: "query:report", at: @now.iso8601)
    events = Rag::ValidationCapture.capture do
      @query = BedrockRagService.allocate.send(:companion_text_retrieve_question, "es un errro",
        diagnosis: Diagnosis.new("E043 MCP7 TKE", true), episode: episode, correlation_id: "query:clarify")
    end

    assert_equal "MCP7 error E043", @query
    trace = events.find { |event| event["kind"] == "fault_code_retrieval" }
    assert_equal({ "query" => "MCP7 error E043", "trigger" => "interpreter_code_focus" }, trace.slice("query", "trigger"))
  end

  test "without code focus a later turn keeps the interpreter search" do
    episode = report("Estoy viendo un BL6. El Er2", code: "Er2", identifiers: [ "BL6" ])

    query = BedrockRagService.allocate.send(:companion_text_retrieve_question, "¿Dónde se identifica el contacto?",
      diagnosis: Diagnosis.new("BL6 contacto de la puerta de piso", false), episode: episode, correlation_id: "query:where")

    assert_equal "BL6 contacto de la puerta de piso Er2", query
  end

  private

  def report(message, code:, identifiers:)
    episode = Rag::ActiveEpisode.open(correlation_id: "query:report", now: @now)
    episode.assign_goal!(message, correlation_id: "query:report")
    episode.append_observation!(message, correlation_id: "query:report")
    episode.write_fact!("fault_code", status: "known", value: code, source: "user", correlation_id: "query:report", at: @now.iso8601)
    identifiers.each { |value| episode.append_identifier!(value, correlation_id: "query:report") }
    episode
  end
end
