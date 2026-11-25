# frozen_string_literal: true

require "test_helper"

class Rag::FunctionalReportTest < ActiveSupport::TestCase
  CID = "photo:8"
  MESSAGE = "Probé la puerta. La alerta desapareció."
  QUESTION = "¿Cuál es el estado de XAB?"
  JOINED_REPLY = { "id" => "r1", "q" => "q1", "p" => "p1", "cid" => CID, "state" => "complete",
                   "sp" => [ [ "technician", 0, 15 ], [ "photo", 0, 11 ] ] }.freeze
  CHECK = { "question_id" => "q1", "part_id" => "p1", "purpose" => "diagnostic" }.freeze

  test "the audit accepts a closure with numbered technician evidence and a photo reply" do
    assert_equal (1..8).to_h { |number| [ "I#{number}", true ] }, audit
  end

  test "the audit checks publication, reply provenance, subject, closure and persisted ordinal" do
    assert_equal [ "I1", "I6", "I8" ], failed(asked: QUESTION, ordinal: 2)
    assert_equal [ "I2" ], failed(stored: [])
    assert_equal [ "I2", "I3" ], failed(photo: "")
    assert_equal [ "I3" ], failed(photo: "XCD cerrado")
    assert_equal [ "I6" ], failed(symptom: "El generador dijo que se cerró")
    assert_equal [ "I4", "I6" ], failed(required: [ CHECK ])
  end

  test "a cleared close records an open diagnostic check as unverified" do
    row = { "id" => "r2", "q" => "q1", "p" => "p1", "cid" => CID, "state" => "deferred", "purpose" => "diagnostic",
            "asked_cid" => "query:1", "src" => "status", "why" => "cleared_in_test" }
    assert_empty failed(replies: [ row ], stored: [], required: [ CHECK ])
  end

  test "a switch needs a supported unique deferral and may never defer safety" do
    row = { "id" => "r2", "q" => "q1", "p" => "p1", "cid" => CID, "state" => "deferred",
            "why" => "Esta lectura distingue la causa [2].", "src" => "manual", "doc" => "manual.pdf", "page" => "8" }
    source = { "number" => 2, "doc" => "manual.pdf", "page" => "8" }
    arguments = { replies: [ row ], action: "new", required: [ CHECK ], sources: [ source ] }
    assert_empty failed(**arguments)
    assert_equal [ "I4" ], failed(**arguments.merge(sources: [ source.merge("page" => "7") ]))
    assert_equal [ "I5" ], failed(**arguments.merge(required: [ CHECK.merge("purpose" => "safety") ]))
    assert_equal [ "I7" ], failed(**arguments.merge(replies: [ row, row.merge("id" => "r3", "cid" => "query:7") ]))
    assert_equal [ "I4" ], failed(**arguments.merge(replies: []))

    photo = row.except("doc", "page").merge("src" => "photo", "photo_cid" => CID, "a" => 0, "b" => 11,
      "why" => "Se observa «XAB cerrado».")
    assert_empty failed(**arguments.merge(replies: [ photo ], sources: []))
    assert_equal [ "I4" ], failed(**arguments.merge(replies: [ photo.merge("photo_cid" => "photo:7") ]))
  end

  private

  def failed(**options)
    audit(**options).reject { |_, passed| passed }.keys
  end

  def audit(asked: nil, ordinal: 8, stored: [ "r1" ], photo: "XAB cerrado", symptom: "La alerta desapareció.",
            replies: [ JOINED_REPLY ], required: [], action: "close", sources: [])
    episode = Rag::ActiveEpisode.open(correlation_id: "query:1", now: Time.current)
    episode.pending_question = {
      "id" => "q1", "purpose" => "diagnostic", "question" => QUESTION,
      "parts" => [ { "id" => "p1", "role" => "main", "text" => QUESTION } ]
    }
    if action == "new"
      asked = "¿Qué se vio en el indicador?"
      pending = { "question" => asked, "id" => "q2" }
    end
    events = [
      { "kind" => "answer_report", "stage" => "memory", "stored" => stored },
      { "kind" => "companion_followup", "action" => action, "deferral_sources" => sources },
      { "kind" => "check_outcome", "required" => required },
      { "kind" => "diagnostic_turn", "status" => "cleared_in_test", "symptom" => symptom, "test" => "Probé la puerta." }
    ].map { |row| row.merge("correlation_id" => CID) }
    summary = { "correlation_id" => CID, "replies" => replies, "pending" => pending, "asked_again" => asked,
                "outcome" => { "turn" => ordinal, "required" => [] } }
    Rag::CheckOutcomeAudit.new(opened: episode, summary: summary, events: events, message: MESSAGE,
      photo_text: photo, sequence: 8).call
  end
end
