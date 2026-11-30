# frozen_string_literal: true

require "test_helper"
require_relative "../../support/field_case_history_helper"

class FieldCases::SpokenAnswerTest < ActiveSupport::TestCase
  include FieldCaseHistoryHelper

  OTIS = "test/fixtures/files/field_companion/otis_29_spoken_replay.json"
  PILOT = "test/fixtures/files/field_companion/pilot_2026_11_19.json"

  {
    3 => [ /guía inferior.*suciedad y residuos/i, /no puede confirmar.*DCL/i,
           /Danebo aplazó.*informado por el técnico/i, /la comprobación era si ya observó.*DOS/i ],
    5 => [ /retirar los residuos.*cerró por completo.*0102 no volvió/i, /sin verificar.*DFC.*DCL/i ],
    6 => [ /DFC se encendió.*0102 no reapareció/i, /DCL sigue sin verificar/i ]
  }.each do |number, facts|
    test "Otis 29 T#{number} speaks the published finding and verification state after reload" do
      rows = JSON.parse(Rails.root.join(OTIS).read)
      replay(rows, number, facts)
    end
  end

  test "28 T4 speaks the technician's observation and uncertainty after reload" do
    rows = JSON.parse(Rails.root.join(PILOT).read).dig("cases", "28", "turns")
    replay(rows, 4, [ /tronco no engancha.*desalineado/i, /no sé todavía si es la causa/i ])
  end

  test "speech strips publication formatting and reads only the linked final question" do
    kase = open_case
    admission = admit(kase, locale: "es")
    context = FieldCases::TurnContext.build(admission.field_case, focus: [])
    cid = admission.turn.correlation_id
    episode = Rag::ActiveEpisode.open(correlation_id: cid, now: Time.current)
    question = "¿Está cerrado? ¿Se mantiene cerrado?"
    episode.pending_question = Rag::PendingQuestion.from_publication(question).merge("asked_cid" => cid, "purpose" => "diagnostic")
    context.update!(active_episode: episode.to_h)
    answer = <<~TEXT
      Hallazgo: La hoja se detuvo en la guía [1, p. 42]. Un rodillo está flojo (páginas 9–10). Una tercera oración.

      **Comprobación:** #{question}
    TEXT

    expected = "La hoja se detuvo en la guía. Un rodillo está flojo. ¿Se mantiene cerrado?"
    assert_equal expected, FieldCases::SpokenAnswer.call(answer, session: context, correlation_id: cid, locale: :es)
    assert_equal expected.split(" ¿").first,
                 FieldCases::SpokenAnswer.call(answer, session: context, correlation_id: "query:unlinked", locale: :es)
  end

  private

  def replay(rows, number, facts)
    kase = open_case
    rows.first(number - 1).each do |row|
      admission = admit_capture(kase, row)
      assert close_turn(kase, admission.turn, published_text: row.fetch("published")).ok?
    end
    row = rows.fetch(number - 1)
    admission = admit_capture(kase, row)
    context = FieldCases::TurnContext.build(admission.field_case, focus: [])
    episode = Rag::ActiveEpisode.open(correlation_id: admission.turn.correlation_id, now: Time.current)
    snapshot = episode.to_h.merge(row.fetch("observed_state")).merge("updated_at" => Time.current.iso8601)
    context.update!(active_episode: snapshot)
    answer = row.fetch("published")
    publisher = FieldCases::TextTurn.new(admission, account: kase.account, user: kase.user)
    closed = publisher.complete({ answer:, citations: [], provenance_segments: [] }, context, prompt_reply: answer)
    assert closed.ok?, closed.error.inspect
    saved = closed.turn.response.fetch("spoken")
    facts.each { |pattern| assert_match pattern, saved }
    assert_operator saved.count("?"), :<=, 1
    assert_no_match(/\[\d|\bpáginas?\b|\bp\.\s*\d|\bPregunta:/i, saved)

    reopened = FieldCases::Read.fetch(account: kase.account, user: kase.user, field_case_id: kase.id)
    assert_equal saved, reopened.payload.fetch("turns").last.dig("response", "spoken")
    assert_equal saved, FieldCases::TextTurn.chat_response(closed.turn.reload).fetch("spoken")
    assert_equal answer, closed.turn.response.fetch("published_text")
  end

  def admit_capture(kase, row)
    cid = row.fetch("correlation_id")
    attributes = { message: row.fetch("message"), correlation_id: cid, locale: "es" }
    if cid.start_with?("photo:")
      attributes.merge!(kind: "photo", attachment_sha256: Digest::SHA256.hexdigest(cid))
    end
    admit(kase, **attributes).tap { |admission| assert admission.ok?, admission.error.inspect }
  end
end
