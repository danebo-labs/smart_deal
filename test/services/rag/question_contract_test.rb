# frozen_string_literal: true

require "test_helper"

# Stage 2 output contract, FIELD_CHECK_OUTCOME on. One question, and after the
# active check is closed with nothing owed, another is published only when its
# own line cites [n]. Synthetic text, no brand. The imperative and the
# cite-after-question borders use the published text of guiones 26 T4 and 29 T5.
class Rag::QuestionContractTest < ActiveSupport::TestCase
  SOURCES = [
    { "document" => "manual-a", "document_key" => "docs/a.pdf", "filename" => "a.pdf", "page" => "3" },
    { "document" => "manual-b", "document_key" => "docs/b.pdf", "filename" => "b.pdf", "page" => "9" }
  ].freeze
  CASES = JSON.parse(Rails.root.join("test/fixtures/files/field_companion/pilot_2026_11_19.json").read).fetch("cases")

  # Flag-on contract. The suite also runs with the variable set to false, and
  # the tests that name the off state say so with with_check_outcome_flag.
  setup do
    @flag_before = ENV["FIELD_CHECK_OUTCOME"]
    ENV["FIELD_CHECK_OUTCOME"] = "true"
  end

  teardown do
    @flag_before.nil? ? ENV.delete("FIELD_CHECK_OUTCOME") : ENV["FIELD_CHECK_OUTCOME"] = @flag_before
  end

  def call(text, closes_clean:, sources: SOURCES)
    Rag::QuestionContract.call(text, closes_clean: closes_clean, sources: sources, locale: :es)
  end

  def pending_of(text)
    Rag::PendingQuestion.from_publication(text, sources: SOURCES, locale: :es)
  end

  # Prose cannot say whether a question is a field clarification or a manual
  # check. No wording earns an exception: a field clarification after a clean
  # close comes as a <seguimiento> field (Rag::FollowupQuestion).
  test "after a clean close no wording keeps an uncited prose question" do
    [
      [ "Entendido: la puerta de cabina no se mueve.", "Pregunta: ¿hay un impedimento visible en el recorrido de la puerta de cabina?" ],
      [ "Registro que la puerta no se mueve.\n\nFalta saber si hay algún impedimento visible.", "Pregunta: ¿ve algún obstáculo visible que impida mover la puerta?" ],
      [ "Registrado: midió 0 Vcc en el punto con la puerta cerrada.", "Pregunta: ¿esa lectura se tomó respecto del punto de referencia de 0 V que la fuente nombra?" ],
      [ "La puerta ahora cierra, pero EA sigue en el display.", "Pregunta: ¿la maniobra se completa con EA todavía en el display?" ],
      [ "La hoja quedó libre.", "Pregunta: ¿el contacto de enganche cierra cuando la puerta queda trabada?" ]
    ].each do |body, question|
      result = call("#{body}\n\n#{question}", closes_clean: true)

      assert_equal body, result.text, question
      assert_nil pending_of(result.text), question
    end
  end

  test "a cited gap still drops the question that cites nothing" do
    text = "Falta saber si el contacto está cerrado. Según [1] el contacto es el límite de cierre.\n\n" \
      "Pregunta: ¿puedes ver el estado del contacto con la puerta cerrada?"
    result = call(text, closes_clean: true)

    assert_nil pending_of(result.text)
    assert_match(/contacto/, result.dropped.first)
  end

  test "a closed check with nothing owed drops a question that cites nothing, and no pending is installed" do
    text = "La lectura que describes coincide con lo esperado. No confirma la causa.\n\nPregunta: ¿el ruido aparece también en subida?"
    result = call(text, closes_clean: true)

    assert_equal "La lectura que describes coincide con lo esperado. No confirma la causa.", result.text
    assert_equal [ "¿el ruido aparece también en subida?" ], result.dropped
    assert_nil pending_of(result.text)
  end

  test "a closed check keeps a question whose own line cites a source and stores its target" do
    text = "Con eso queda cerrada la comprobación.\n\n¿La fuente [1] indica un segundo punto de medida en la placa?"
    result = call(text, closes_clean: true)

    assert_equal text, result.text
    assert_empty result.dropped
    assert_equal [ "manual-a" ], pending_of(result.text).fetch("targets").pluck("item")
  end

  test "29 T5 border: the citation that follows the question in its line keeps the question" do
    published = CASES.fetch("29").fetch("turns").fetch(4).fetch("published")
    result = call(published, closes_clean: true, sources: Array.new(21) { |index| SOURCES[index.zero? ? 0 : 1] })

    assert_equal published, result.text
    assert_empty result.dropped
  end

  test "a citation in the labelled paragraph right above the question keeps the question" do
    text = "Cierre del paso.\n\nComprobación: según [2] el punto se lee con el cuadro energizado.\n\n¿El punto marca el valor esperado?"
    result = call(text, closes_clean: true)

    assert_equal text, result.text
    assert_empty result.dropped
  end

  test "an open or unanswered check keeps the question that cites nothing, with no targets" do
    text = "Anotado lo que reportas.\n\n¿Cuál de las dos paradas desenclavaste?"
    result = call(text, closes_clean: false)

    assert_equal text, result.text
    assert_equal [], pending_of(result.text).fetch("targets")
  end

  test "26 T4 border: a labelled imperative check without a question mark counts as the question" do
    published = CASES.fetch("26").fetch("turns").fetch(3).fetch("published")
    result = call(published, closes_clean: true)

    assert_not_includes result.text, "Comprobación:"
    assert_not_includes result.text, "repite la maniobra"
    assert_includes result.text, "La fuente indica: «SA es \"1\" si el patín retráctil está retirado» [5]."
    assert_includes result.text, "La referencia describe el manual"
    assert_equal 1, result.dropped.size
    assert_nil pending_of(result.text)

    kept = call(published, closes_clean: false)
    assert_equal published, kept.text
  end

  test "a labelled imperative check that cites in its own line is kept" do
    text = "Resultado anotado.\n\nComprobación: repite el cierre y registra lo que indica [1] en el panel."
    result = call(text, closes_clean: true)

    assert_equal text, result.text
    assert_empty result.dropped
  end

  test "an imperative line without a fixed label is not read as a question" do
    text = "Resultado anotado.\n\nRepite el cierre y dime si la hoja traba."
    assert_equal text, call(text, closes_clean: true).text
  end

  test "only one question is published: an earlier question line that cites nothing is dropped" do
    text = "Dato anotado.\n\n¿La puerta cierra en automático?\n\nPregunta: ¿el contacto marca continuidad con la hoja cerrada [1]?"
    result = call(text, closes_clean: false)

    assert_equal "Dato anotado.\n\nPregunta: ¿el contacto marca continuidad con la hoja cerrada [1]?", result.text
    assert_equal [ "¿La puerta cierra en automático?" ], result.dropped
    assert_equal "¿el contacto marca continuidad con la hoja cerrada [1]?", pending_of(result.text).fetch("question")
  end

  test "an earlier question line that cites a source is kept" do
    text = "Según [1], ¿el ajuste está en el valor de fábrica?\n\n¿Cambiaste el ajuste después del corte?"
    assert_equal text, call(text, closes_clean: false).text
  end

  test "a text that is only the uncited question is kept: the contract never publishes nothing" do
    text = "¿La puerta cierra en automático?"
    result = call(text, closes_clean: true)

    assert_equal text, result.text
    assert_empty result.dropped
  end

  test "the label goes with the question, including a leading qualifier" do
    text = "Eso cierra el paso.\n\nPróxima comprobación: ¿la hoja llega al final del recorrido?"
    result = call(text, closes_clean: true)

    assert_equal "Eso cierra el paso.", result.text
  end

  test "the question that shares its line with other text is cut and the rest stays" do
    text = "Eso cierra el paso. ¿Aparece de nuevo la falla?"
    result = call(text, closes_clean: true)

    assert_equal "Eso cierra el paso.", result.text
  end

  test "a trailing notice line stays after the dropped question" do
    notice = I18n.t("rag.controller_reference_boundary", locale: :es)
    text = "Eso cierra el paso.\n\n¿Aparece de nuevo la falla?\n\n#{notice}"
    result = call(text, closes_clean: true)

    assert_equal "Eso cierra el paso.\n\n#{notice}", result.text
  end

  test "with FIELD_CHECK_OUTCOME=false the text is returned as it came" do
    text = "Eso cierra el paso.\n\n¿Aparece de nuevo la falla?\n\n¿Otra más?"
    with_check_outcome_flag("false") do
      result = call(text, closes_clean: true)

      assert_equal text, result.text
      assert_empty result.dropped
    end
  end

  def closed_episode(turn, correlation_id)
    episode = Rag::ActiveEpisode.open(correlation_id: "query:seed", now: Time.zone.parse("2026-11-20T12:00:00Z"))
    episode.pending_question = {
      "type" => "documented_context", "id" => "q1", "question" => "¿La puerta cierra?",
      "parts" => [ { "id" => "p1", "role" => "main", "text" => "¿La puerta cierra?" } ]
    }
    report = Rag::AnswerContract.apply!(
      episode, turn: turn, correlation_id: correlation_id, contract: true, field: "present",
      proposals: [ { "question_id" => "q1", "part_id" => "p1", "state" => "complete", "quote" => turn } ]
    )
    assert_equal [ "r1" ], report.fetch("stored")
    episode
  end

  test "the generation step cuts the uncited question once the turn closed the check, and only then" do
    service = BedrockRagService.allocate
    service.instance_variable_set(:@companion_direct_turn, true)
    text = "Con eso queda cerrada.\n\n¿Aparece otra falla?"
    run = lambda do |episode, cid = "query:t"|
      service.send(:apply_question_contract, text, sources: SOURCES, episode: episode, conv_session: nil, correlation_id: cid, locale: :es)
    end

    assert_equal "Con eso queda cerrada.", run.call(closed_episode("Sí, cierra.", "query:t"))
    assert_equal text, run.call(closed_episode("Sí, cierra.", "query:t"), "query:later"), "another turn: nothing settled now"
    assert_equal text, run.call(nil)
    with_check_outcome_flag("false") { assert_equal text, run.call(closed_episode("Sí, cierra.", "query:t")) }
    service.instance_variable_set(:@companion_direct_turn, false)
    assert_equal text, run.call(closed_episode("Sí, cierra.", "query:t"))
  end

  test "the question the contract keeps is the one from_publication stores" do
    text = "Dato anotado.\n\n¿La puerta cierra en automático?\n\nPregunta: ¿el contacto marca continuidad según [2]?"
    result = call(text, closes_clean: true)

    assert_equal text.sub("¿La puerta cierra en automático?\n\n", ""), result.text
    assert_equal [ "manual-b" ], pending_of(result.text).fetch("targets").pluck("item")
  end
end
