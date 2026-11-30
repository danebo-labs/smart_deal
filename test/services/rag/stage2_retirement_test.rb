# frozen_string_literal: true

require "test_helper"

# Stage 2 of docs/field_companion/DISENO_FIELD_COMPANION_20261119.md. The
# lexical rules stay out of the only path. FIELD_CHECK_OUTCOME=false does not
# bring them back. Synthetic turns, no brand.
class Rag::Stage2RetirementTest < ActiveSupport::TestCase
  CASES = JSON.parse(Rails.root.join("test/fixtures/files/field_companion/pilot_2026_11_19.json").read).fetch("cases")
  NOW = Time.zone.parse("2026-11-20T12:00:00Z")

  def perceive(raw, turn, episode: Rag::ActiveEpisode.new)
    Rag::TurnPerception.build(raw, turn: turn, episode: episode, catalog: nil, viewer_account: nil)
  end

  def pending_episode(question, correlation_id: "query:seed")
    episode = Rag::ActiveEpisode.open(correlation_id: correlation_id, now: NOW)
    episode.pending_question = {
      "type" => "documented_context", "id" => "q1", "question" => question,
      "parts" => [ { "id" => "p1", "role" => "main", "text" => question } ]
    }
    episode
  end

  # STATED_TEMPERATURE

  test "a stated temperature the tool omitted stays out of the observations" do
    turn = "Medí 26 grados centígrados junto al gabinete. El filtro está sucio"
    raw = { "move" => "report", "assertions" => [], "observations" => [ "El filtro está sucio" ],
            "pending_resolution" => nil, "clarification_target" => nil }

    [ "false", nil ].each do |flag|
      result = perceive(raw, turn)
      assert result.valid
      assert_equal [ "El filtro está sucio" ], result.observations
    end
    listed = raw.merge("observations" => [ "Medí 26 grados centígrados junto al gabinete", "El filtro está sucio" ])
    [ "false", nil ].each do |flag|
      assert_includes perceive(listed, turn).observations, "Medí 26 grados centígrados junto al gabinete"
    end
  end

  # complete_literal_reply

  test "23 T2: a partial the interpreter returned stays partial" do
    row = CASES.fetch("23").fetch("turns").fetch(1)
    episode = -> { Rag::ActiveEpisode.parse(row.fetch("before"), now: Time.iso8601(row.fetch("at"))) }
    state = ->(raw) { perceive(raw, row.fetch("message"), episode: episode.call).part_replies.sole.fetch("state") }
    complete = row.fetch("tool").deep_dup.tap { |raw| raw["part_replies"].first["state"] = "complete" }

    assert_equal "partial", row.fetch("tool").dig("part_replies", 0, "state")
    [ "false", nil ].each do |flag|
      assert_equal "partial", state.call(row.fetch("tool")), "the interpreter's word stands, Ruby does not rescue it by wording"
      assert_equal "complete", state.call(complete)
    end
  end

  test "an unknown the tool gave to a one-word answer that picks an option stays unknown" do
    episode = -> { pending_episode("¿La válvula está abierta o cerrada?") }
    raw = { "move" => "answer_pending", "assertions" => [], "observations" => [], "pending_resolution" => "value",
            "clarification_target" => nil,
            "part_replies" => [ { "question_id" => "q1", "part_id" => "p1", "state" => "unknown", "quote" => "Cerrada" } ] }

    [ "false", nil ].each do |flag|
      assert_equal "unknown", perceive(raw, "Cerrada.", episode: episode.call).part_replies.sole.fetch("state")
    end
  end

  # CompoundCheckReply.recover

  test "a report that matches every clause of a conjunctive check does not bind a reply by wording" do
    turn = "El contacto cierra y el trinco traba."
    raw = {
      "move" => "answer_pending", "assertions" => [], "observations" => [], "pending_resolution" => "value",
      "clarification_target" => nil, "part_replies" => [],
      "checks" => [
        { "subject" => "El contacto cierra", "status" => "done", "result" => "cierra" },
        { "subject" => "el trinco traba", "status" => "done", "result" => "traba" }
      ]
    }
    episode = -> { pending_episode("¿El contacto cierra y el trinco traba?") }

    [ "false", nil ].each do |flag|
      result = perceive(raw, turn, episode: episode.call)
      assert result.valid, result.invalid_reason
      assert_empty result.part_replies
      assert result.adjustments.none? { |row| row["rule"] == "bind_compound_check" }
    end
  end

  # open_reply? on the contract route

  test "with a contract episode a reply with no part_replies is not read as answering by wording" do
    question = "¿La válvula 4 está abierta?"
    raw = { "move" => "answer_pending", "assertions" => [], "observations" => [ "La válvula 4 está abierta" ],
            "pending_resolution" => "value", "clarification_target" => nil }
    turn = "La válvula 4 está abierta"

    [ "false", nil ].each do |flag|
      assert_not_equal "answer_pending", perceive(raw, turn, episode: pending_episode(question)).move
    end
  end

  test "the generation step no longer rewrites a follow-up with the retired lexical rules" do
    service = BedrockRagService.allocate
    text = "El filtro limpio no cambia el código.\n\n¿Actúa el enclavamiento de la puerta?"

    assert_not service.respond_to?(:legacy_followup_rules)
    assert_not Rag::CompanionDirectAnswer.respond_to?(:err14_followup)
    assert_includes text, "¿Actúa el enclavamiento de la puerta?"
    assert_includes text, "¿Actúa el enclavamiento de la puerta?"
  end

  test "a stored complete reply keeps the published closing question" do
    episode = pending_episode("¿Sigue marcando EA?")
    episode.write_fact!("fault_code", status: "known", value: "EA", source: "user", correlation_id: "query:seed", at: NOW.iso8601)
    turn = "Si confirmo que la maniobra se completa, el display sigue sin mostrar EA ni otra falla"
    report = Rag::AnswerContract.apply!(
      episode, turn: turn, correlation_id: "query:t12", contract: true, field: "present",
      proposals: [ { "question_id" => "q1", "part_id" => "p1", "state" => "complete", "quote" => turn } ]
    )
    assert_equal [ "r1" ], report.fetch("stored"), report.inspect
    text = "La maniobra queda confirmada.\n\n¿El EA no vuelve a aparecer?"
    assert_includes text, "¿El EA no vuelve a aparecer?"
  end
end
