# frozen_string_literal: true

require "test_helper"
require_relative "../../support/case_capture_replay"

# Pilot trace of 2026-12-12, field case 106, field turn 500 (image 3d7ba07d).
# The technician reported that the code disappears. The draft cited nothing
# and named the mode to return to («funcionamiento normal»): that was read
# as a state without evidence and the whole turn was replaced by the notice
# that no guidance could be prepared, ahead of the decided question.
class Rag::Case106TraceReplayTest < ActiveSupport::TestCase
  include CaseCaptureReplay

  TURN = CaseCaptureReplay.load_capture("kone_case106_20261212.json").fetch("turns").first
  QUESTION = "¿Al volver el ascensor a funcionamiento normal, la falla 109 vuelve a aparecer en el display?"
  KEPT = "Con el código 109 desaparecido en modo de inspección, el bloqueo ya no aparece en ese modo."

  test "the production draft is published with its decided question, without the abstention notice" do
    replay = replay_turn(TURN, manufacturer: "KONE")
    answer = replay.answer

    assert_not_includes answer, "No pude preparar una orientación fiable"
    assert_includes answer, KEPT
    assert_includes answer, "Vuelva el ascensor a funcionamiento normal y observe el display."
    assert answer.end_with?(QUESTION), answer
    assert_equal :answered, replay.result[:route_outcome]
    assert_not replay.result[:companion_contract_invalid]
    assert_empty replay.result[:citations]
    # The controller checks the same text again before presenting it.
    assert_nil Rag::CompanionTurnPublication.after_guards(answer, replay.result[:companion_publication], locale: :es)
    assert_equal QUESTION, replay.pending.fetch("question")
  end

  test "an uncited sentence that states a state leaves, and the rest stays ahead of the decided question" do
    stated = "En ese modo el LED del variador queda apagado."
    draft = TURN.fetch("draft").sub(KEPT, "#{KEPT} #{stated}")
    replay = replay_turn(TURN, draft: draft, manufacturer: "KONE")
    answer = replay.answer

    assert_not_includes answer, "No pude preparar una orientación fiable"
    assert_includes answer, KEPT
    assert_not_includes answer, stated
    assert answer.end_with?(QUESTION), answer
    assert_equal :answered, replay.result[:route_outcome]
    assert_not replay.result[:companion_contract_invalid]
    assert_nil Rag::CompanionTurnPublication.after_guards(answer, replay.result[:companion_publication], locale: :es)
    assert_equal QUESTION, replay.pending.fetch("question")
  end

  # Live replay 2026-12-12 (kone_109_1012_dash, turn 2): the draft's only
  # sentence paraphrased the row with a number and left with it. The notice
  # that no guidance could be prepared opened the turn ahead of the question.
  test "a draft emptied of its unbacked sentence publishes the decided question alone" do
    emptied = "Falta saber si la falla vuelve en funcionamiento normal, porque esa es la condición que el manual documenta [1]."
    draft = TURN.fetch("draft").sub(/\A.*?(?=<marco>)/m, "#{emptied}\n\n")
    replay = replay_turn(TURN, draft: draft, manufacturer: "KONE")

    assert_equal QUESTION, replay.answer
    assert_equal :answered, replay.result[:route_outcome]
    assert_not replay.result[:companion_contract_invalid]
    assert_empty replay.result[:citations]
    assert_nil Rag::CompanionTurnPublication.after_guards(replay.answer, replay.result[:companion_publication], locale: :es)
    assert_equal QUESTION, replay.pending.fetch("question")
  end
end
