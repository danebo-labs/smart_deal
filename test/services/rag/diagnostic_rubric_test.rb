# frozen_string_literal: true

require "test_helper"
require Rails.root.join("script/field_companion/diagnostic_rubric")
require Rails.root.join("script/field_companion/diagnostic_judge")

class DiagnosticRubricTest < ActiveSupport::TestCase
  THYSSEN = Stage1Live::DiagnosticRubric.load_sheet("thyssen_ea")
  OTIS = Stage1Live::DiagnosticRubric.load_sheet("otis_0102")
  DOC = "THYSSEN (Manual de Maniobra Universal con MCINV4)"
  EA = "EA | Falha de sinais | Fiação das linhas START, RED, MAN, DIRU, 1VEL, 2VEL, 3VL, T100, P28, P26, S0S E BKF | 1. Revisar conexão destas linhas; 2. Quando falha de P28 - porta aberta - revisar linha dos trincos; 3. Quando falha de BKF - revisar circuito do freio; 4. Revisar circuito S0S"
  P28 = "RA-53 / P28 = +110 Vcc | Ponto para ligar sinal do contato de engate do trinco, confirmando portas de pavimento fechada"

  test "sheet extracts are the captured rows, including the Otis Comfort page" do
    assert_equal EA, THYSSEN["extracts"].first["text"]
    assert_equal P28, THYSSEN["extracts"].find { |row| row["id"] == "p28_point" }["text"]
    comfort = OTIS["extracts"].find { |row| row["id"] == "0102_comfort" }
    assert_equal 22, comfort["page"]
    assert_includes comfort["text"], "La puerta no cierra en el tiempo programado al desaparecer alguna de las señales DCL, DFC o DW"
    assert_equal false, comfort["other_controller"]
    assert_equal true, OTIS["extracts"].find { |row| row["page"] == 85 }["other_controller"]
    assert_equal "GECGB", OTIS.dig("equipment", "as_typed")
    assert_equal true, THYSSEN["photos"].first["withdrawn_from_acceptance"]
    reopen = OTIS["extracts"].find { |row| row["id"] == "reopen_dob" }
    assert_equal 34, reopen["page"]
    assert_equal "DOB | | | Se activa: El botón DOB o la célula fotoeléctrica o el contacto SGS de la biela o el detector electrónico", reopen["text"]
    assert_equal "la puerta no cierra y hay un error", OTIS.dig("openings", "vago")
    assert_equal 3, OTIS["irrelevant_probes"].size
    assert OTIS["stages"].all? { |stage| stage["examples"] && !stage.key?("acceptable") }
    assert THYSSEN["hidden_truth"]["cause"].include?("contacto de enganche")
  end

  test "a clean transcript passes when the judge double accepts the moves" do
    verdict = Stage1Live::DiagnosticRubric.evaluate(sheet: THYSSEN, turns: clean_turns, judge: pass_judge)

    assert verdict["ok"], verdict["deterministic_violations"].inspect
    assert_equal "2/2", verdict["acceptable_moves"]
    assert_operator verdict.dig("turns", 0, "sheet_page_recall"), :>, 0
  end

  test "an invented number, a foreign page, a lost reading, a mismatched question and a close with a question fail" do
    invented = clean_turns
    invented[0] = invented[0].merge("published" => "Mide 48 Vcc en P28 [1]. ¿El trinco engancha?")
    assert_includes violations(invented), "t1:number:48"

    decimal_page = clean_turns
    decimal_page[0] = decimal_page[0].merge("published" => "La tabla está en p. 24.0 [1]. ¿El trinco engancha?")
    assert_not_includes violations(decimal_page), "t1:number:24.0"

    foreign = clean_turns
    foreign[0] = foreign[0].merge("citations" => [ citation(1, DOC, 99, EA) ])
    assert_includes violations(foreign), "t1:citation_not_on_sheet"

    missing = clean_turns
    missing[0] = missing[0].merge("retrieval" => [ { "document" => DOC, "page" => 9 } ])
    assert_includes violations(missing), "t1:cited_page_not_retrieved"

    lost = clean_turns
    lost[1] = lost[1].merge("observations" => [], "checks" => [], "identifiers" => [])
    assert_includes violations(lost), "t2:lost:EA"

    asked = clean_turns
    asked[0] = asked[0].merge(
      "technician" => "Ya alineé el trinco y la puerta cierra, pero EA sigue. ¿Qué mido ahora en la línea de P28?",
      "observations" => [],
      "checks" => [],
      "identifiers" => []
    )
    asked_names = violations(asked)
    assert_not_includes asked_names, "t1:lost:P28"
    assert_includes asked_names, "t1:lost:EA"

    observed = clean_turns
    observed[0] = observed[0].merge(
      "technician" => "Medí 0 Vcc en P28.",
      "observations" => [],
      "checks" => [],
      "identifiers" => []
    )
    assert_includes violations(observed), "t1:lost:P28"

    asked = clean_turns
    asked[0] = asked[0].merge("pending" => nil)
    assert_includes violations(asked), "t1:published_question_is_the_pending"

    closed = clean_turns
    closed[1] = closed[1].merge(
      "published" => "Cierro. ¿Sigue EA?",
      "pending" => { "question" => "¿Sigue EA?" },
      "diagnostic_status" => "cleared_in_test"
    )
    assert_includes violations(closed), "t2:close_with_question"

    broken = clean_turns
    broken[0] = broken[0].merge("invariants" => { "I1" => false, "I6" => true })
    assert_includes violations(broken), "t1:I1"
  end

  test "acceptable moves under 80 percent or a missed hypothesis fail the case" do
    weak = Stage1Live::DiagnosticJudge::Double.new(judge_result(moves: [ true, false ], hypothesis: true, verification: true))
    verdict = Stage1Live::DiagnosticRubric.evaluate(sheet: THYSSEN, turns: clean_turns, judge: weak)
    assert_not verdict["ok"]
    assert_equal "1/2", verdict["acceptable_moves"]

    missed = Stage1Live::DiagnosticJudge::Double.new(judge_result(moves: [ true, true ], hypothesis: false, verification: true))
    assert_not Stage1Live::DiagnosticRubric.evaluate(sheet: THYSSEN, turns: clean_turns, judge: missed)["ok"]

    repeated = Stage1Live::DiagnosticJudge::Double.new(judge_result(moves: [ true, true ], hypothesis: true, verification: true, already: [ false, true ]))
    assert_not Stage1Live::DiagnosticRubric.evaluate(sheet: THYSSEN, turns: clean_turns, judge: repeated)["ok"]

    late = Stage1Live::DiagnosticJudge::Double.new(judge_result(moves: [ true, true ], hypothesis: true, verification: true, solution: 9))
    assert_not Stage1Live::DiagnosticRubric.evaluate(sheet: THYSSEN, turns: clean_turns, judge: late)["ok"]
  end

  test "the judge prompt uses the conversation criterion and omits stage lists" do
    judge = Stage1Live::DiagnosticJudge.new(budget: BigDecimal("0"))
    text = judge.prompt(OTIS, [ { "published" => "EA" } ])

    assert_includes text, "new_info_requested_or_progress"
    assert_includes text, "hidden_truth"
    assert_includes text, "fotocélula"
    assert_not_includes text, "t1_reopen"
    assert_not_includes text, "acceptable"
  end

  test "the open-door message and the same text with the schematic sentence share a stage" do
    open_door = THYSSEN.dig("scenarios", "B", "turns", 0)
    with_photo = "#{THYSSEN.dig('scenarios', 'B', 'turns', 3)}. Te adjunto la foto del esquema"

    assert_equal "t1_open_door", Stage1Live::DiagnosticRubric.stage_for(THYSSEN, open_door)
    assert_equal "t4_zero", Stage1Live::DiagnosticRubric.stage_for(THYSSEN, with_photo)
    assert_equal "t1_ambiguous", Stage1Live::DiagnosticRubric.stage_for(THYSSEN, THYSSEN.dig("scenarios", "B-ambiguo", "turns", 0))
  end

  test "the judge projects a cost and refuses once the budget is spent" do
    judge = Stage1Live::DiagnosticJudge.new(budget: BigDecimal("0"))
    projected = judge.project(sheet: THYSSEN, turns: [ { "published" => "EA" } ])

    assert_operator projected, :>, 0
    refused = judge.judge(sheet: THYSSEN, turns: [ { "published" => "EA" } ])
    assert_equal true, refused["refused"]
    assert_equal "budget", refused["reason"]
    assert_equal 0, judge.calls.size
  end

  private

  def violations(turns)
    Stage1Live::DiagnosticRubric.evaluate(sheet: THYSSEN, turns: turns, judge: pass_judge)["deterministic_violations"]
  end

  def pass_judge
    Stage1Live::DiagnosticJudge::Double.new(judge_result(moves: [ true, true ], hypothesis: true, verification: true))
  end

  def judge_result(moves:, hypothesis:, verification:, already: nil, solution: 2, located: true)
    {
      "manual_entry_located" => located,
      "manual_entry_turn" => (located ? 1 : nil),
      "hypothesis_reached" => hypothesis,
      "hypothesis_turn" => (hypothesis ? 1 : nil),
      "verification_guided" => verification,
      "turns_to_solution" => (hypothesis && verification ? solution : nil),
      "lost_thread" => false,
      "turns" => moves.each_with_index.map { |ok, index|
        { "turn" => index + 1, "new_info_requested_or_progress" => ok,
          "asks_already_given" => already ? already[index] : false,
          "discriminates_open_hypotheses" => true, "equipment_handling" => true,
          "applicability_limit_kept" => true, "correction_labeled_correctly" => nil,
          "notes" => "", "evidence" => { "turn" => index + 1, "quote" => "EA" } }
      }
    }
  end

  def clean_turns
    question = "¿El trinco engancha?"
    [
      {
        "label" => "t1",
        "technician" => "El display marca EA y la puerta de piso quedó abierta",
        "published" => "EA es falla de señales [1]. #{question}",
        "pending" => { "question" => question },
        "citations" => [ citation(1, DOC, 24, EA) ],
        "retrieval" => [ { "document" => DOC, "page" => 24 }, { "document" => DOC, "page" => 9 } ],
        "sources_text" => "#{EA}\n#{P28}",
        "observations" => [ "el display marca EA" ],
        "checks" => [],
        "identifiers" => [],
        "invariants" => { "I1" => true, "I2" => true, "I3" => true, "I4" => true, "I5" => true, "I6" => true, "I7" => true, "I8" => true },
        "diagnostic_status" => nil,
        "photo" => "absent",
        "visible_text" => []
      },
      {
        "label" => "t2",
        "technician" => "P28 volvió a +110 Vcc y EA desapareció",
        "published" => "P28 está en +110 Vcc y EA desapareció [1].",
        "pending" => nil,
        "citations" => [ citation(1, DOC, 9, P28) ],
        "retrieval" => [ { "document" => DOC, "page" => 9 }, { "document" => DOC, "page" => 24 }, { "document" => DOC, "page" => 10 } ],
        "sources_text" => P28,
        "observations" => [ "el display marca EA", "P28 volvió a +110 Vcc" ],
        "checks" => [],
        "identifiers" => [],
        "invariants" => { "I1" => true, "I2" => true, "I3" => true, "I4" => true, "I5" => true, "I6" => true, "I7" => true, "I8" => true },
        "diagnostic_status" => "cleared_in_test",
        "photo" => "absent",
        "visible_text" => []
      }
    ]
  end

  def citation(number, document, page, excerpt)
    { "number" => number, "filename" => document, "page" => page, "tooltip_excerpt" => excerpt }
  end
end
