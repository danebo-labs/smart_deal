# frozen_string_literal: true

require "test_helper"

# Pilot case 42 (SDI direction, S03 row): retrieval anchors, a declared check
# settled by a later reading, and the publication gate on table rows.
class Rag::Case42SdiDirectionTest < ActiveSupport::TestCase
  Diagnosis = Struct.new(:search)
  Perception = Struct.new(:checks, :settled_checks, :move, keyword_init: true)

  S03_ROW = "| S03 | Encoder Dir. | Error del encoder | Un viaje controlado desde la TCBC / GECB o activando el POR | " \
            "Los canales A y B del encoder de rescate están cambiados; Fases no válidas entre los canales A y B | " \
            "Cambiar el parámetro SDI-Dir (0 por 1 ó 1 por 0) o intercambiar entre sí los cables, en el conector P7.4 por el P7.5 de la SPBC_III |"
  LED_TABLE = "Tabla de LED rojo. Estado 3: cambiar el parámetro SDI-DIR si los canales A y B del encoder de rescate están cambiados."
  LED_CHECK = "Todavía no he hecho la lectura del LED de avería del SDI."
  READING = "Se iluminó el led rojo número 3."

  setup do
    @now = Time.zone.parse("2026-12-02 10:00:00 UTC")
  end

  test "the retrieval query keeps the declared code and board and drops the open check wording" do
    episode = case_episode
    search = "SDI LED avería 3 indicador dirección parpadea en marcha"

    query = with_open_parts([ { "text" => "¿Qué LED de avería del SDI queda encendido?" } ]) do
      BedrockRagService.allocate.send(:companion_text_retrieve_question, "texto", diagnosis: Diagnosis.new(search), episode: episode)
    end

    assert_equal "#{search} S03 Encoder DIR SPBC_III", query
    assert_not_includes query, "¿"
    assert_not_includes query, "OTIS"
  end

  test "without interpreter search the open check is still the retrieval fallback" do
    query = with_open_parts([ { "text" => "¿Qué LED queda encendido?" } ]) do
      BedrockRagService.allocate.send(:companion_text_retrieve_question, "Se ilumina el 3", diagnosis: nil, episode: case_episode)
    end

    assert_equal "Se ilumina el 3\n¿Qué LED queda encendido?", query
  end

  test "an anchor already in the search is not repeated" do
    anchors = Rag::CaseRetrievalAnchors.call(case_episode, search: "SDI S03 encoder DIR en la SPBC III", limit: 442)

    assert_empty anchors
  end

  test "the interpreter's settled check marks the declared reading done in the episode" do
    episode = case_episode
    perception = Perception.new(checks: [], settled_checks: [ { "prior" => 0, "result" => READING } ], move: "report")

    reducer(episode, perception).send(:write_checks)

    check = episode.checks.first
    assert_equal "done", check["status"]
    assert_equal READING, check["result"]
    assert_equal "query:249", check["correlation_id"]
    assert_equal "query:248", check["declared_cid"]
    assert_equal check, Rag::ActiveEpisode.parse(episode.to_h, now: @now).checks.first
  end

  test "without the reading the declared check stays not done" do
    episode = case_episode
    reducer(episode, Perception.new(checks: [], settled_checks: [], move: "report")).send(:write_checks)

    assert_equal "not_done", episode.checks.first["status"]
  end

  test "the numbered perception accepts only a literal span for a stored not-done check" do
    turn = "Al terminar el viaje, consulté la lectura de la avería del SDI. #{READING}"
    spans = Rag::TurnSpans.new(turn)
    reading = (0..60).find { |index| spans[index]&.text == READING }
    raw = { "settled_checks" => [ { "span" => reading, "prior" => 0 }, { "span" => reading, "prior" => 4 } ] }

    perception = Rag::NumberedPerception.new(raw, spans: spans, episode: case_episode, turn: turn, explicit_case: true)

    assert_equal [ { "prior" => 0, "result" => READING } ], perception.settled_checks
    assert_includes perception.field_drops, { "field" => "settled_checks[1].prior", "reason" => "prior_check_out_of_range" }
  end

  test "a technician deferral from the declaring turn stops counting once that check is settled" do
    episode = case_episode
    outcome = Rag::CheckOutcome.allocate
    outcome.instance_variable_set(:@episode, episode)
    assert_empty outcome.send(:reported_declarations)

    episode.settle_check!(0, result: READING, correlation_id: "query:249")
    assert_equal Set["query:248"], outcome.send(:reported_declarations)
  end

  test "a literal action quote from a table row is not voided by a negation in another cell" do
    sentence = "Para S03 la fuente da «intercambiar entre sí los cables, en el conector P7.4 por el P7.5 de la SPBC_III» [1]."
    kept = Rag::CompanionClaimBacking.call(text: sentence, sources: [ { "content" => S03_ROW } ], technician_texts: [])

    assert_equal sentence, kept.text

    negated = "| E1 | No intercambiar los cables del encoder |"
    dropped = Rag::CompanionClaimBacking.call(
      text: "La fuente indica «intercambiar los cables del encoder» [1].", sources: [ { "content" => negated } ], technician_texts: []
    )
    assert_equal [ "unverified_quote" ], dropped.removed.pluck("reason")
  end

  test "an abbreviation period followed by a lowercase word does not split the cited sentence" do
    sentence = "La fuente documenta que el fallo S03 Encoder Dir. tiene como causa «Los canales A y B del encoder de rescate están cambiados» [1]."
    kept = Rag::CompanionClaimBacking.call(text: sentence, sources: [ { "content" => S03_ROW } ], technician_texts: [])

    assert_equal sentence, kept.text
    assert_empty kept.removed
  end

  test "an unbacked claim is dropped whole instead of leaving its opening phrase" do
    [
      "Para el estado 3 del LED, la fuente describe correcciones condicionadas a ese cruce [1].",
      "El estado 3 del LED de diagnóstico, en cambio, tiene ramas condicionadas al intercambio de los canales A y B del encoder de rescate [1]."
    ].each do |sentence|
      result = Rag::CompanionClaimBacking.call(text: sentence, sources: [ { "content" => LED_TABLE } ], technician_texts: [])

      assert_empty result.text.strip, sentence
    end
  end

  private

  def with_open_parts(parts)
    original = Rag::AnswerContract.method(:open_parts)
    Rag::AnswerContract.define_singleton_method(:open_parts) { |_episode| parts }
    yield
  ensure
    Rag::AnswerContract.define_singleton_method(:open_parts, original)
  end

  def case_episode
    episode = Rag::ActiveEpisode.open(correlation_id: "query:246", now: @now)
    episode.write_fact!("manufacturer", status: "known", value: "OTIS", source: "catalog", correlation_id: "query:247", at: @now.iso8601)
    episode.write_fact!("fault_code", status: "known", value: "S03 Encoder DIR", source: "user", correlation_id: "query:248", at: @now.iso8601)
    episode.append_identifier!("SDI", correlation_id: "query:247")
    episode.append_identifier!("SPBC_III", correlation_id: "query:247")
    episode.upsert_check!({ "subject" => LED_CHECK, "status" => "not_done" }, correlation_id: "query:248")
    episode
  end

  def reducer(episode, perception)
    Rag::WorkContextReducer.new(episode: episode, perception: perception, decision: nil, turn: READING,
                                correlation_id: "query:249", now: @now)
  end
end
