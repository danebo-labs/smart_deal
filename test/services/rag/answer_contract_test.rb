# frozen_string_literal: true

require "test_helper"

# Synthetic contract objects. These turns are not captured model output.
# A stored reply is a reference into history. Ruby checks the reference.
# The same normalized wording of a closed part is that publication again.
# A different wording is not decided to be the same question.
class Rag::AnswerContractTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  MAIN = "¿La válvula 4 está abierta?"
  CLARIFICATION = "¿El indicador encendido es el de marcha o el de fallo?"
  BOTH = "X no sé, Y sí"
  T1 = "Estoy con un Fermator VF5+. Después de un corte de alimentación, al volver la corriente la puerta abrió muy despacio. ¿Por dónde empiezo?"
  T2 = "Fue solo la primera apertura. Después volvió a abrir y cerrar como antes."
  SLOW = "¿La primera apertura después del corte fue lenta?"
  SLOW_OBSERVATION = "Después de un corte de alimentación, al volver la corriente la puerta abrió muy despacio"
  LED_STATUS_QUESTION = "¿Lo que ves coincide con «El sistema obtiene alimentación pero no funciona y el LED “STATUS” se encuentra apagado.» [2] o con «El LED “STATUS” está activado y la puerta no obedece a las señales.» [2]?"

  setup do
    @user = users(:one)
    @account = accounts(:legacy)
  end

  test "both clauses survive reload and only the named clause is unknown" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN, shown: CLARIFICATION)
      main_id = part_id(episode, "main")
      clarification_id = part_id(episode, "clarification")
      answer(session, BOTH, [
        reply_for(episode, main_id, "unknown", BOTH, "X no sé"),
        reply_for(episode, clarification_id, "complete", BOTH, "Y sí")
      ])
      stored = reload_episode(session)
      lines = Rag::AnswerContract.context_lines(stored, session.reload)

      assert_equal "unknown", Rag::AnswerContract.part_state(stored, main_id)
      assert_equal "complete", Rag::AnswerContract.part_state(stored, clarification_id)
      assert lines.any? { |line| line.include?("X no sé") && line.include?("unknown") }
      assert lines.any? { |line| line.include?("Y sí") && line.include?("complete") }
      assert_equal MAIN, stored.pending_question["parts"].find { |part| part["role"] == "main" }["text"]
      assert_equal CLARIFICATION, stored.pending_question["parts"].find { |part| part["role"] == "clarification" }["text"]
    end
  end

  test "a partial clause stays open and keeps its text" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      text = "La válvula 4 abre solo un tramo."
      answer(session, text, [ reply_for(episode, part_id(episode, "main"), "partial", text, "solo un tramo") ])
      stored = reload_episode(session)
      payload = pending_payload(stored)

      assert_equal "partial", Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
      assert_includes payload["questions"].first["parts"].pluck("id"), part_id(stored, "main")
      assert_includes Rag::AnswerContract.context_lines(stored, session.reload).join("\n"), "solo un tramo"
    end
  end

  test "the published main and its clarification both reach the interpreter" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN, shown: CLARIFICATION)
      payload = pending_payload(episode)
      parts = payload["questions"].first["parts"]

      assert_equal "documented_context", payload["clarification_target"]
      assert_match(/\Aq\d+\z/, payload["questions"].first["id"])
      assert_equal [ "main", "clarification" ], parts.pluck("role")
      assert_equal [ MAIN, CLARIFICATION ], parts.pluck("text")
      assert parts.all? { |part| part["id"].match?(/\Ap\d+\z/) }
    end
  end

  test "a paraphrasing replan keeps the published formulation" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      paraphrase = "¿Sigue abierta la válvula 4 en este momento?"
      prepared = Rag::CompanionPlan.prepare(
        raw_question: paraphrase, chunks: [ chunk ], episode: episode, session: session, correlation_id: "query:replan"
      )
      check = plan_result(paraphrase)
      kept = Rag::CompanionPlan.published_pending(
        "texto que no repite la formulación publicada",
        check,
        prepared,
        { "question_ref" => episode.pending_question["id"], "question" => paraphrase }
      )

      assert_equal MAIN, kept["question"]
      assert_equal MAIN, kept["parts"].find { |part| part["role"] == "main" }["text"]
      assert_equal episode.pending_question["id"], kept["id"]
    end
  end

  test "resolving the main keeps the clarification open" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN, shown: CLARIFICATION)
      answer(session, "La válvula 4 está abierta.", [
        reply_for(episode, part_id(episode, "main"), "complete")
      ])
      stored = reload_episode(session)
      payload = pending_payload(stored)

      assert_equal "complete", Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
      assert_nil Rag::AnswerContract.part_state(stored, part_id(stored, "clarification"))
      assert_equal CLARIFICATION, stored.pending_question["question"]
      assert_nil stored.pending_question["shown"]
      assert_equal [ CLARIFICATION ], payload["questions"].first["parts"].pluck("text")
      assert_equal CLARIFICATION, payload["question"]
    end
  end

  test "resolving a clarification does not close the main" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN, shown: CLARIFICATION)
      answer(session, "Es el de marcha.", [
        reply_for(episode, part_id(episode, "clarification"), "complete")
      ])
      stored = reload_episode(session)
      payload = pending_payload(stored)

      assert_nil Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
      assert_equal "complete", Rag::AnswerContract.part_state(stored, part_id(stored, "clarification"))
      assert_equal MAIN, stored.pending_question["question"]
      assert_equal [ MAIN ], payload["questions"].first["parts"].pluck("text")
    end
  end

  test "a reference to an answered part does not reopen it" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      answer(session, "No sé si la válvula 4 está abierta.", [
        reply_for(episode, part_id(episode, "main"), "unknown")
      ])
      stored = reload_episode(session)
      facts = Rag::CompanionCaseFacts.build(stored, session: session)
      prepared = Rag::CompanionPlan.prepare(
        raw_question: MAIN, chunks: [ chunk ], episode: stored, session: session, correlation_id: "query:again"
      )
      checked = Rag::CompanionPlanCheck.call(
        { "links" => [], "steps" => [], "question" => MAIN, "question_about" => [], "part_ref" => part_id(stored, "main") },
        facts: facts, statements: prepared.statements, turns: []
      )
      session.record_assistant_turn!(
        "Sigo con la pregunta publicada.",
        user_id: @user.id, correlation_id: "query:keep-#{SecureRandom.hex(2)}",
        pending_question: nil, expected_episode_id: stored.episode_id
      )
      kept = reload_episode(session)

      assert_nil checked.question
      assert checked.rejections.any? { |row| row["reason"] == "part_settled" }
      assert_equal MAIN, kept.pending_question["question"]
      assert_equal "unknown", Rag::AnswerContract.part_state(kept, part_id(kept, "main"))
      payload = pending_payload(kept, session)
      assert_nil payload["question"]
      correction = payload["corrections"].find { |row| row["part_id"] == part_id(kept, "main") }
      assert_equal "r1", correction["id"]
      assert_equal "unknown", correction["state"]
      assert_includes correction["text"], "No sé si la válvula 4 está abierta."
    end
  end

  test "an unknown part repeated without references is part_settled" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN, shown: CLARIFICATION)
      answer(session, "No sé si la válvula 4 está abierta.", [
        reply_for(episode, part_id(episode, "main"), "unknown")
      ])
      stored = reload_episode(session)
      facts = Rag::CompanionCaseFacts.build(stored, session: session)
      checked = check_again(session, MAIN)

      assert_equal [ MAIN ], facts.settled_part_texts
      assert_nil Rag::AnswerContract.part_state(stored, part_id(stored, "clarification"))
      assert stored.observations.none? { |item| item.dig("answers", "r") == "unknown" }
      assert stored.observations.none? { |item| item.dig("answers", "q").present? }
      assert_nil checked.question
      assert_equal "part_settled", checked.rejections.find { |row| row["part"] == "question" }["reason"]
      assert_equal MAIN, checked.rejections.find { |row| row["part"] == "question" }["value"]

      # Case, accents, and spacing fold through the existing normalizer.
      folded = "¿LA  valvula 4 esta ABIERTA?"
      folded_check = check_again(session, folded)
      assert_nil folded_check.question
      assert_equal "part_settled", folded_check.rejections.find { |row| row["part"] == "question" }["reason"]
    end
  end

  test "a complete part repeated without references is part_settled" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN, shown: CLARIFICATION)
      answer(session, "La válvula 4 está abierta.", [
        reply_for(episode, part_id(episode, "main"), "complete")
      ])
      stored = reload_episode(session)
      checked = check_again(session, MAIN)

      assert_equal "complete", Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
      assert_nil Rag::AnswerContract.part_state(stored, part_id(stored, "clarification"))
      assert stored.observations.none? { |item| item.dig("answers", "q").present? }
      assert_nil checked.question
      assert_equal "part_settled", checked.rejections.find { |row| row["part"] == "question" }["reason"]
    end
  end

  test "an open clarification stays accepted after another part is settled" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN, shown: CLARIFICATION)
      answer(session, "No sé si la válvula 4 está abierta.", [
        reply_for(episode, part_id(episode, "main"), "unknown")
      ])
      stored = reload_episode(session)
      facts = Rag::CompanionCaseFacts.build(stored, session: session)
      checked = check_again(session, CLARIFICATION)

      assert_equal [ MAIN ], facts.settled_part_texts
      assert_nil Rag::AnswerContract.part_state(stored, part_id(stored, "clarification"))
      assert_equal CLARIFICATION, checked.question
      assert checked.rejections.none? { |row| row["reason"] == "part_settled" }
    end
  end

  test "a measurement in the same turn is not the unknown datum" do
    turn = "No sé si la válvula 4 está abierta. En el borne 12 medí 24 V."
    voltage = "¿Qué tensión hay en el borne 12?"
    with_flags do
      [ nil, "No sé si la válvula 4 está abierta." ].each do |clause|
        session = boot_session
        episode = publish(session, MAIN)
        answer(session, turn, [
          reply_for(episode, part_id(episode, "main"), "unknown", clause && turn, clause)
        ])
        stored = reload_episode(session)
        checked, text = review_scope(session, voltage, scope_chunk, "Tensión del borne 12.")

        assert_equal "unknown", Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
        assert_equal [ "Primera apertura." ], stored.replies.last["t"].pluck("item")
        assert_equal clause || turn, Rag::AnswerContract.reconstruct(stored.replies.last, session)
        assert_equal voltage, checked.question
        assert checked.rejections.none? { |row| row["reason"] == "declared_unknown" }
        assert checked.limits.none? { |row| row["item"] == "Tensión del borne 12." }
        assert_not_includes text, "Indicaste que no puedes distinguirlo; la indicación de «Tensión del borne 12.»"
      end
    end
  end

  test "an unknown contact does not make the voltage of one terminal unknown" do
    contact = "¿Hay un contacto cerrado entre #21 y #23?"
    told = "No sé si hay un contacto cerrado entre #21 y #23."
    turn = "#{told} En la entrada #23 medí 24 V."
    voltage = "¿Qué tensión hay en la entrada #23?"
    with_flags do
      [ nil, told ].each do |clause|
        session = boot_session
        episode = publish(session, contact)
        answer(session, turn, [
          reply_for(episode, part_id(episode, "main"), "unknown", clause && turn, clause)
        ])
        stored = reload_episode(session)
        checked, text = review_scope(session, voltage, contact_chunk, "Tensión de la entrada 23.")

        assert_equal "unknown", Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
        assert_equal contact, stored.pending_question["parts"].find { |part| part["role"] == "main" }["text"]
        assert_equal clause || turn, Rag::AnswerContract.reconstruct(stored.replies.last, session)
        assert_equal voltage, checked.question
        assert checked.rejections.none? { |row| row["reason"] == "declared_unknown" }
        assert checked.limits.none? { |row| row["item"] == "Tensión de la entrada 23." }
        assert_not_includes text, "Indicaste que no puedes distinguirlo; la indicación de «Tensión de la entrada 23.»"
      end
    end
  end

  test "a declared clause keeps its slice and does not become an open question" do
    turn = "No sé si la válvula 4 está abierta. No sé qué tensión hay en el borne 12."
    extra = "No sé qué tensión hay en el borne 12."
    other = "El borne 12 quedó sin medir."
    with_flags do
      session = boot_session
      episode = publish(session, MAIN, shown: CLARIFICATION)
      answer(session, turn, [
        reply_for(episode, part_id(episode, "main"), "unknown"),
        declared_reply(episode, turn, extra),
        declared_reply(episode, turn, extra)
      ], observations: [ turn ])
      stored = reload_episode(session)
      reloaded = reload_episode(session)
      declared = stored.pending_question["parts"].select { |part| part["role"] == "declared" }
      reply = stored.replies.find { |row| row["p"] == declared.first["id"] }
      payload = pending_payload(stored, session)
      block = Rag::CompanionCaseFacts.build(stored, session: session).prompt_block
      prior = {
        "type" => "documented_context", "question" => MAIN, "id" => "q8",
        "targets" => [ target("Primera apertura.") ],
        "parts" => [ { "id" => "p8", "role" => "main", "text" => MAIN } ]
      }

      assert_equal [ extra ], declared.pluck("text")
      assert_equal extra, reloaded.pending_question["parts"].find { |part| part["role"] == "declared" }["text"]
      assert_equal extra, Rag::AnswerContract.reconstruct(reply, session)
      assert_nil reply["t"]
      assert_equal "unknown", Rag::AnswerContract.part_state(reloaded, declared.first["id"])
      assert_equal "overlap", session.last_answer_report["refused"].first["reason"]
      assert_equal CLARIFICATION, stored.pending_question["question"]
      assert_nil stored.pending_question["shown"]
      assert_not_includes payload.dig("questions", 0, "parts").pluck("id"), declared.first["id"]
      assert payload["corrections"].any? { |row| row["part_id"] == declared.first["id"] && row["state"] == "unknown" }
      assert_includes block, "Parte declarada #{declared.first['id']} de #{stored.pending_question['id']}, estado unknown: «#{extra}»."
      assert_includes stored.observations.pluck("text"), turn
      assert stored.observations.all? { |item| item["answers"].nil? }
      assert_equal [ { "id" => "p8", "role" => "main", "text" => MAIN } ], Rag::PendingQuestion.coerce(prior)["parts"]

      later = "#{turn} #{other}"
      answer(session, later, [ declared_reply(reload_episode(session), later, other) ])
      ranged = "x"
      answer(session, ranged, [ {
        "question_id" => stored.pending_question["id"], "part_id" => nil, "state" => "unknown"
      } ])
      assert_equal "invalid_span", session.last_answer_report["refused"].first["reason"]
      answer(session, ranged, [ {
        "question_id" => stored.pending_question["id"], "part_id" => nil, "state" => "complete",
        "quote" => ranged
      } ])
      assert_equal "invalid_state", session.last_answer_report["refused"].first["reason"]
      two = reload_episode(session)
      second = two.pending_question["parts"].select { |part| part["role"] == "declared" }
      assert_equal [ extra, other ], second.pluck("text")

      answer(session, later, [ declared_reply(two, later, "sin medir") ])
      assert_equal "declared_limit", session.last_answer_report["refused"].first["reason"]
      assert_equal 2, reload_episode(session).pending_question["parts"].count { |part| part["role"] == "declared" }

      current = reload_episode(session)
      target = current.pending_question["parts"].find { |part| part["text"] == extra }
      kept = current.replies.find { |row| row["p"] == target["id"] }
      answer(session, later, [ reply_for(current, target["id"], "complete") ])
      assert_equal "settled", session.last_answer_report["refused"].first["reason"]
      answer(session, later, [
        reply_for(current, target["id"], "complete", later, other, supersedes: [ kept["id"] ])
      ])
      corrected = reload_episode(session)
      assert_equal extra, corrected.pending_question["parts"].find { |part| part["id"] == target["id"] }["text"]
      assert_equal "complete", Rag::AnswerContract.part_state(corrected, target["id"])
      assert_equal other, Rag::AnswerContract.reconstruct(
        corrected.replies.reverse.find { |row| row["p"] == target["id"] }, session
      )
      assert_nil corrected.replies.reverse.find { |row| row["p"] == target["id"] }["t"]
    end
  end

  test "declared offsets from different messages are not the same span" do
    first = "No sé la válvula 4. No sé el borne 12."
    left = "No sé la válvula 4."
    second = "No sé el LED de marcha."
    third = "No sé el potenciómetro."
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      answer(session, first, [
        declared_reply(episode, first, left),
        declared_reply(episode, first, first)
      ], correlation_id: "query:span-same")
      assert_equal "overlap", session.last_answer_report["refused"].first["reason"]

      answer(session, second, [
        declared_reply(reload_episode(session), second, second)
      ], correlation_id: "query:span-other")
      reloaded = reload_episode(session)
      declared = reloaded.pending_question["parts"].select { |part| part["role"] == "declared" }
      replies = declared.map { |part| reloaded.replies.find { |row| row["p"] == part["id"] } }

      assert_equal [ left, second ], declared.pluck("text")
      assert_equal [ 0, 0 ], replies.pluck("a")
      assert_equal [ "query:span-same", "query:span-other" ], replies.pluck("cid")
      assert_equal left, Rag::AnswerContract.reconstruct(replies[0], session)
      assert_equal second, Rag::AnswerContract.reconstruct(replies[1], session)

      answer(session, third, [
        declared_reply(reloaded, third, third)
      ], correlation_id: "query:span-third")
      assert_equal "declared_limit", session.last_answer_report["refused"].first["reason"]
      assert_equal 2, reload_episode(session).pending_question["parts"].count { |part| part["role"] == "declared" }
    end
  end

  test "a declared clause that does not fit is refused without keeping the part" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      12.times do |index|
        episode.append_observation!(
          format("Falla %02d ", index) + ("m#{index}" * 40),
          correlation_id: "pad-d-#{index}"
        )
      end
      session.update!(active_episode: episode.to_h)
      clause = "No sé el borne 12. " * 120
      turn = clause
      before = reload_episode(session)
      answer(session, turn, [ declared_reply(before, turn, clause.strip) ])
      stored = reload_episode(session)

      assert_equal "budget", session.last_answer_report["refused"].first["reason"]
      assert_empty session.last_answer_report["stored"]
      assert_equal before.pending_question["parts"], stored.pending_question["parts"]
      assert_equal before.id_seq, stored.id_seq
      assert_empty stored.replies
    end
  end

  test "declared references are explicit and links do not identify the datum" do
    told = "No sé si hay un contacto cerrado entre #21 y #23."
    measured = "En la entrada #23 medí 24 V."
    turn = "#{told} #{measured}"
    voltage = "¿Qué tensión hay en la entrada #23?"
    contact = "¿Hay un contacto cerrado entre #21 y #23?"
    with_flags do
      session = boot_session
      episode = publish(session, contact, shown: CLARIFICATION)
      answer(session, turn, [
        reply_for(episode, part_id(episode, "main"), "unknown"),
        declared_reply(episode, turn, told)
      ], observations: [ measured ])
      stored = reload_episode(session)
      declared = stored.pending_question["parts"].find { |part| part["role"] == "declared" }
      open_part = part_id(stored, "clarification")
      note = "Nota de medición aparte."
      content = "#{note}\n#{contact_chunk}"
      prepared = Rag::CompanionPlan.prepare(
        raw_question: voltage, chunks: [ chunk.merge(content: content) ], episode: stored, session: session,
        correlation_id: "query:links-#{SecureRandom.hex(2)}"
      )
      linked = prepared.statements.statements.find { |row| row.kind == "text" && row.item.nil? }
      voltage_item = prepared.statements.statements.find { |row| row.kind == "item" && row.text == "Tensión de la entrada 23." }
      links = [
        { "fact" => "O1", "statement" => linked.id, "reading" => "" },
        { "fact" => "O999", "statement" => linked.id, "reading" => "" }
      ]
      missing = review_scope(session, voltage, content, "Tensión de la entrada 23.", links: links).first
      named = review_scope(session, voltage, content, "Tensión de la entrada 23.", part_ref: declared["id"], links: links).first
      other = review_scope(session, voltage, content, "Tensión de la entrada 23.", part_ref: "ninguna", links: links).first
      invalid = review_scope(session, voltage, content, "Tensión de la entrada 23.", part_ref: "p999").first
      word = review_scope(session, voltage, content, "Tensión de la entrada 23.", part_ref: "otra").first
      open_ref = review_scope(session, voltage, content, "Tensión de la entrada 23.", part_ref: open_part).first
      blank = review_scope(session, "", content, "Tensión de la entrada 23.").first
      same_words = review_scope(session, told, content, "Tensión de la entrada 23.", part_ref: "ninguna").first
      legacy = boot_legacy
      publish(legacy, contact)
      answer(legacy, turn, [ {
        "question_id" => "q1", "part_id" => nil, "state" => "unknown",
        "quote" => told
      } ])

      assert_equal told, declared["text"]
      assert_nil stored.replies.find { |row| row["p"] == declared["id"] }["t"]
      assert_includes stored.observations.pluck("text"), measured
      assert stored.observations.all? { |item| item["answers"].nil? }
      assert_equal "part_ref_missing", missing.rejections.find { |row| row["part"] == "question" }["reason"]
      assert_nil missing.question
      assert_equal 1, missing.links.size
      assert_equal "unknown_fact", missing.rejections.find { |row| row["part"] == "link" }["reason"]
      assert missing.limits.none? { |row| row["item"] == "Tensión de la entrada 23." }
      assert_equal "part_settled", named.rejections.find { |row| row["part"] == "question" }["reason"]
      assert_nil named.question
      assert named.limits.none? { |row| row["item"] == "Tensión de la entrada 23." }
      assert_equal 1, named.links.size
      assert_equal voltage, other.question
      assert other.rejections.none? { |row| row["reason"] == "part_ref_missing" }
      assert_equal 1, other.links.size
      assert_equal "part_ref_missing", invalid.rejections.find { |row| row["part"] == "question" }["reason"]
      assert_equal "part_ref_missing", word.rejections.find { |row| row["part"] == "question" }["reason"]
      assert_equal voltage, open_ref.question
      assert open_ref.rejections.none? { |row| row["reason"] == "part_ref_missing" }
      assert blank.rejections.none? { |row| row["reason"] == "part_ref_missing" }
      assert_equal "part_settled", same_words.rejections.find { |row| row["part"] == "question" }["reason"]
      assert_equal "not_contract", legacy.last_answer_report["refused"].first["reason"]
      legacy_question = reload_episode(legacy).pending_question
      assert legacy_question.nil? || Array(legacy_question["parts"]).none? { |part| part["role"] == "declared" }
      assert linked
      assert voltage_item
    end
  end

  test "normalized equality does not reject a paraphrase of a settled part" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN, shown: CLARIFICATION)
      answer(session, "No sé si la válvula 4 está abierta.", [
        reply_for(episode, part_id(episode, "main"), "unknown")
      ])
      # The settled-part guard is normalized equality, so this paraphrase is
      # not that part. The quote is also an observation, and that fact is
      # what rejects the question.
      paraphrase = "¿Sigue abierta la válvula 4 en este momento?"
      facts = Rag::CompanionCaseFacts.build(reload_episode(session), session: session)
      checked = check_again(session, paraphrase)
      reason = checked.rejections.find { |row| row["part"] == "question" }&.dig("reason").to_s

      assert_includes facts.settled_part_texts, MAIN
      assert_not_includes facts.settled_part_texts, paraphrase
      assert_nil checked.question
      assert_match(/\Arepeats_fact:O/, reason)
      assert checked.rejections.none? { |row| row["reason"] == "part_settled" }
    end
  end

  test "a valid reference to a settled part still rejects that part" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN, shown: CLARIFICATION)
      answer(session, "No sé si la válvula 4 está abierta.", [
        reply_for(episode, part_id(episode, "main"), "unknown")
      ])
      stored = reload_episode(session)
      paraphrase = "¿Sigue abierta la válvula 4 en este momento?"
      assert_not_equal Rag::CompanionPlanCheck.normal(paraphrase), Rag::CompanionPlanCheck.normal(MAIN)
      checked = check_again(session, paraphrase, part_ref: part_id(stored, "main"))
      rejection = checked.rejections.find { |row| row["part"] == "question" }

      assert_nil checked.question
      assert_equal "part_settled", rejection["reason"]
      assert_equal paraphrase, rejection["value"]
      assert_equal "unknown", Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
    end
  end

  test "closed wording stays part_settled with any reference" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN, shown: CLARIFICATION)
      answer(session, "No sé si la válvula 4 está abierta.", [
        reply_for(episode, part_id(episode, "main"), "unknown")
      ])
      stored = reload_episode(session)

      assert_equal "q1", stored.pending_question["id"]
      assert_equal "unknown", Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
      assert_nil Rag::AnswerContract.part_state(stored, part_id(stored, "clarification"))
      assert_not_includes stored.pending_question["parts"].pluck("id"), "p9"

      [
        check_again(session, MAIN),
        check_again(session, MAIN, part_ref: part_id(stored, "clarification")),
        check_again(session, MAIN, part_ref: "principal"),
        check_again(session, MAIN, part_ref: " "),
        check_again(session, MAIN, part_ref: "null"),
        check_again(session, MAIN, part_ref: "p9"),
        check_again(session, MAIN, question_ref: "q1")
      ].each do |checked|
        assert_nil checked.question
        rejection = checked.rejections.find { |row| row["part"] == "question" }
        assert_equal "part_settled", rejection["reason"]
        assert_equal MAIN, rejection["value"]
      end
    end
  end

  test "an invalid association keeps the turn and the pending" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      text = "No sé cuál es el dato pedido ahora."
      2.times do
        answer(session, text, [ {
          "question_id" => episode.pending_question["id"],
          "part_id" => "p999",
          "state" => "unknown"
        } ])
      end
      stored = reload_episode(session)
      history = session.reload.conversation_history.select { |message| message["role"] == "user" && message["content"] == text }

      assert_equal MAIN, stored.pending_question["question"]
      assert_empty stored.replies
      assert_equal 0, stored.id_seq["r"]
      assert_equal 2, history.size
      assert_nil Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
    end
  end

  test "an invalid association does not clear a referent clarification" do
    with_flags do
      session = boot_session
      episode = reload_episode(session)
      episode.pending_question = { "type" => "referent" }
      session.update!(active_episode: episode.to_h)
      session.record_user_turn!(
        "No sé a cuál de los dos me refiero.",
        user_id: @user.id, correlation_id: "query:referent-#{SecureRandom.hex(2)}",
        interpreter_client: tool_client(
          "unclear", [],
          target: "referent",
          part_replies: [ { "question_id" => "q9", "part_id" => "p999", "state" => "unknown" } ]
        )
      )
      stored = reload_episode(session)

      assert_equal "referent", stored.pending_question["type"]
      assert_empty stored.replies
    end
  end

  test "a contradiction keeps both versions and a correction keeps the history" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      pid = part_id(episode, "main")
      first = "La válvula queda abierta."
      second = "La válvula queda cerrada."
      third = "Corrijo: queda abierta de nuevo."
      answer(session, first, [ reply_for(episode, pid, "complete") ])
      answer(session, second, [ reply_for(episode, pid, "contradictory") ])
      answer(session, third, [ reply_for(episode, pid, "complete", supersedes: [ "r1", "r2" ]) ])
      stored = reload_episode(session)
      lines = Rag::AnswerContract.context_lines(stored, session.reload)

      assert_equal %w[r1 r2 r3], stored.replies.pluck("id")
      assert_equal 3, stored.id_seq["r"]
      assert_equal "complete", Rag::AnswerContract.part_state(stored, pid)
      assert_includes lines.join("\n"), first
      assert_includes lines.join("\n"), second
      assert_includes lines.join("\n"), third
      assert_equal [ "r3" ], Rag::AnswerContract.current_replies(stored, pid).pluck("id")
    end
  end

  test "a settled part stays available for correction and an invalid supersedes is ignored" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      pid = part_id(episode, "main")
      first = "La válvula queda abierta."
      answer(session, first, [ reply_for(episode, pid, "complete") ])
      settled = reload_episode(session)
      payload = pending_payload(settled, session)
      prepared = Rag::CompanionPlan.prepare(
        raw_question: "¿Qué sigue?", chunks: [ chunk ], episode: settled, session: session, correlation_id: "query:correct"
      )

      assert_nil payload["question"]
      assert_equal [ "r1" ], payload["corrections"].pluck("id")
      assert_includes prepared.user, first
      assert_includes prepared.user, "r1"
      assert_not Rag::AnswerContract.open_part?(settled, settled.pending_question, settled.pending_question["parts"].first)

      answer(session, "Corrijo: queda cerrada.", [ reply_for(settled, pid, "complete", supersedes: [ "r1" ]) ])
      corrected = reload_episode(session)
      assert_equal [ "r2" ], Rag::AnswerContract.current_replies(corrected, pid).pluck("id")
      assert_includes corrected.replies.pluck("id"), "r1"
      assert_includes Rag::AnswerContract.context_lines(corrected, session.reload).join("\n"), first

      before = corrected.replies.map(&:dup)
      answer(session, "Otra corrección que no cita la vigente.", [
        reply_for(corrected, pid, "complete", supersedes: [ "r9" ])
      ])
      kept = reload_episode(session)

      assert_equal "invalid_supersedes", session.last_answer_report["refused"].first["reason"]
      assert_empty session.last_answer_report["stored"]
      assert_equal before.pluck("id"), kept.replies.pluck("id")
      assert_equal [ "r2" ], Rag::AnswerContract.current_replies(kept, pid).pluck("id")
    end
  end

  test "a contradiction reaches the planner as two versions and not as a resolved fact" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      pid = part_id(episode, "main")
      first = "La válvula queda abierta."
      second = "La válvula queda cerrada."
      answer(session, first, [ reply_for(episode, pid, "complete") ])
      answer(session, second, [ reply_for(episode, pid, "contradictory") ])
      stored = reload_episode(session)
      lines = Rag::AnswerContract.context_lines(stored, session).join("\n")
      prepared = Rag::CompanionPlan.prepare(
        raw_question: "¿Qué sigue?", chunks: [ chunk ], episode: stored, session: session, correlation_id: "query:conflict"
      )
      payload = pending_payload(stored, session)

      assert_includes lines, first
      assert_includes lines, second
      assert_includes lines, "en conflicto"
      assert_includes lines, "Ninguna queda elegida como hecho resuelto."
      assert_includes prepared.user, first
      assert_includes prepared.user, second
      assert_includes prepared.user, "Ninguna queda elegida como hecho resuelto."
      assert_equal [ "r1", "r2" ], payload["conflicts"].first["reply_ids"]
      assert_includes payload["question"], "válvula"
    end
  end

  test "legacy answers still bind and a contract episode does not bind by stems" do
    with_flags do
      legacy_session = boot_legacy
      publish(legacy_session, MAIN)
      answer(legacy_session, "No sé")
      legacy = reload_episode(legacy_session)
      report = legacy_session.last_answer_report

      assert_nil legacy.qc
      assert_not legacy_session.reload.active_episode.key?("qc")
      assert_equal "legacy", report["route"]
      assert_equal "absent", report["field"]
      assert_empty report["stored"]
      assert legacy.observations.any? { |item| item.dig("answers", "r") == "unknown" }

      session = boot_session
      episode = publish(session, MAIN)
      unknown_before = reload_episode(session).observations.count { |item| item.dig("answers", "r") == "unknown" }
      answer(session, "No sé")
      contract = reload_episode(session)
      refused = session.last_answer_report

      assert_equal 1, episode.qc
      assert_equal "contract", refused["route"]
      assert_equal "absent", refused["field"]
      assert_empty refused["stored"]
      assert_empty contract.replies
      assert_equal unknown_before, contract.observations.count { |item| item.dig("answers", "r") == "unknown" }
      assert_equal MAIN, contract.pending_question["question"]
    end
  end

  test "an empty list and an invalid list do not invent an association" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      answer(session, "No sé", [])
      empty = session.last_answer_report
      stored = reload_episode(session)

      assert_equal "empty", empty["field"]
      assert_equal "contract", empty["route"]
      assert_empty empty["stored"]
      assert_empty stored.replies
      assert_equal MAIN, stored.pending_question["question"]

      answer(session, "No sé", "no es una lista")
      invalid = session.last_answer_report
      kept = reload_episode(session)

      assert_equal "invalid", invalid["field"]
      assert_empty invalid["stored"]
      assert_empty kept.replies
      assert kept.observations.none? { |item| item.dig("answers", "r") == "unknown" }
      assert_equal MAIN, kept.pending_question["question"]
    end
  end

  test "publishing a question leaves a legacy episode on the legacy reading" do
    with_flags do
      session = boot_legacy
      publish(session, "¿Está el piloto encendido?")
      answer(session, "No sé", [ {
        "question_id" => "q1", "part_id" => "p1", "state" => "unknown"
      } ])
      interpreted = reload_episode(session)

      assert_equal "legacy", session.last_answer_report["route"]
      assert_equal "not_contract", session.last_answer_report["refused"].first["reason"]
      assert_empty interpreted.replies
      assert_nil interpreted.qc
      assert interpreted.observations.any? { |item| item.dig("answers", "r") == "unknown" }

      publish(session, MAIN)
      published = reload_episode(session)
      assert_nil published.qc
      assert_nil published.pending_question["id"]
      assert_nil published.pending_question["parts"]
      answer(session, "No sé")
      followed = reload_episode(session)
      bound = followed.observations.find { |item| item.dig("answers", "r") == "unknown" }

      assert_equal "legacy", session.last_answer_report["route"]
      assert_equal "absent", session.last_answer_report["field"]
      assert_empty followed.replies
      assert_nil followed.qc
      assert_equal MAIN, bound.dig("answers", "q")
    end
  end

  test "a valid contract reply does not also close the part by stems" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      answer(session, "No sé", [ reply_for(episode, part_id(episode, "main"), "unknown") ])
      stored = reload_episode(session)

      assert_equal [ "r1" ], session.last_answer_report["stored"]
      assert_equal "unknown", Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
      assert stored.observations.none? { |item| item.dig("answers", "r") == "unknown" }
      assert_equal MAIN, stored.pending_question["question"]
    end
  end

  test "a source that left the history is not reused as a reconstructed answer" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      clause = "La válvula 4 está abierta del todo."
      answer(session, clause, [ reply_for(episode, part_id(episode, "main"), "complete") ])
      stored = reload_episode(session)
      assert_includes Rag::AnswerContract.reconstruct(stored.replies.last, session), clause

      session.update!(conversation_history: Array.new(ConversationSession::MAX_HISTORY) { |index|
        {
          "role" => "user",
          "content" => "relleno #{index}",
          "correlation_id" => "query:fill-#{index}",
          "ts" => Time.current.iso8601
        }
      })
      lines = Rag::AnswerContract.context_lines(stored, session.reload)
      missing = lines.find { |line| line.include?("r1") }

      assert_nil Rag::AnswerContract.reconstruct(stored.replies.last, session)
      assert_includes missing, "no se reconstruyó"
      assert_includes missing, "no se usa como respuesta reconstruida"
      assert_not_includes missing, "complete"
      assert_not_includes missing, clause
      assert_equal "complete", Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
    end
  end

  test "a persisted reply omitted from the case budget is not treated as present in that context" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      marker = "COLA_PRESUPUESTO"
      body = ("dato " * 800) + marker
      assert_operator body.length, :>, SessionContextBuilder::COMPANION_CASE_BUDGET
      quote = ("dato " * 680) + marker
      answer(session, body, [ reply_for(episode, part_id(episode, "main"), "partial", body, quote) ])
      stored = reload_episode(session)
      context = SessionContextBuilder.companion_context(session, episode: stored)

      assert_equal [ "r1" ], stored.replies.pluck("id")
      assert_includes Rag::AnswerContract.reconstruct(stored.replies.last, session), marker
      assert_not_includes context, marker
      assert_not_includes context, "q1.p1 partial"
    end
  end

  test "synthetic contract replies stay under the episode budget" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN, shown: CLARIFICATION)
      main_id = part_id(episode, "main")
      clarification_id = part_id(episode, "clarification")
      sizes = {}
      sizes["published"] = persisted_bytes(session)
      answer(session, "La válvula abre.", [ reply_for(episode, main_id, "partial", "La válvula abre.", "abre") ])
      sizes["partial"] = persisted_bytes(session)
      answer(session, "El indicador es el de marcha.", [
        reply_for(episode, clarification_id, "complete", "El indicador es el de marcha.", "marcha")
      ])
      sizes["clarification"] = persisted_bytes(session)
      answer(session, "La válvula queda abierta.", [ reply_for(episode, main_id, "complete", supersedes: [ "r1" ]) ])
      sizes["correction"] = persisted_bytes(session)
      answer(session, "La válvula queda cerrada.", [ reply_for(episode, main_id, "contradictory") ])
      sizes["contradiction"] = persisted_bytes(session)
      assert sizes.values.all? { |bytes| bytes <= Rag::ActiveEpisode::MAX_BYTES }, sizes.inspect
      assert_operator sizes["contradiction"], :>, sizes["published"]
      stored = reload_episode(session)
      assert_equal "contradictory", Rag::AnswerContract.part_state(stored, main_id)
      assert_equal "complete", Rag::AnswerContract.part_state(stored, clarification_id)
    end
  end

  test "a reply that does not fit is refused without dropping stored text" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      pid = part_id(episode, "main")
      12.times do |index|
        episode.append_observation!(
          format("Falla %02d ", index) + ("m#{index}" * 40),
          correlation_id: "pad-o-#{index}"
        )
      end
      6.times do |index|
        episode.upsert_check!(
          {
            "subject" => format("Comprobar punto %02d ", index) + ("s#{index}" * 20),
            "status" => "done",
            "result" => format("resultado %02d ", index) + ("r#{index}" * 16)
          },
          correlation_id: "pad-c-#{index}"
        )
      end
      session.update!(active_episode: episode.to_h)
      padded = reload_episode(session)
      observation_count = padded.observations.size
      kept_text = nil
      refused = nil
      # The quote is an observation already stored, so it is not copied again.
      # The reply itself is what runs out of episode budget.
      padded.observations.pluck("text").each do |text|
        before = reload_episode(session).replies.size
        answer(session, text, [ reply_for(padded, pid, "partial") ])
        after = reload_episode(session)
        if after.replies.size == before
          refused = text
          assert_equal "budget", session.last_answer_report["refused"].first["reason"]
          assert_empty session.last_answer_report["stored"]
          break
        end
        kept_text = text
      end
      stored = reload_episode(session)
      lines = Rag::AnswerContract.context_lines(stored, session.reload).join("\n")

      assert kept_text, "bytes=#{JSON.generate(stored.serial_hash).bytesize} replies=#{stored.replies.size}"
      assert refused, "bytes=#{JSON.generate(stored.serial_hash).bytesize} replies=#{stored.replies.size}"
      assert_equal observation_count, stored.observations.size
      assert_includes session.conversation_history.map { |message| message["full_content"].presence || message["content"] }, refused
      assert_includes lines, kept_text
      persisted = JSON.generate(session.active_episode)
      assert_operator persisted.bytesize, :<=, Rag::ActiveEpisode::MAX_BYTES
    end
  end

  test "a turn past the history preview reconstructs from the stored text" do
    with_flags do
      session = boot_session
      episode = publish(session, MAIN)
      body = ("A" * 650) + "COLA_LARGA"
      start, finish = span_for(body, "COLA_LARGA")
      client = tool_client("report", [], part_replies: [
        reply_for(episode, part_id(episode, "main"), "partial", body, "COLA_LARGA")
      ])
      session.record_user_turn!(
        body, user_id: @user.id, correlation_id: "query:long-#{SecureRandom.hex(2)}",
        interpreter_client: client
      )
      stored = reload_episode(session)
      message = session.conversation_history.find { |item| item["role"] == "user" && item["full_content"] == body }
      reply = stored.replies.last
      sent = JSON.parse(client.payloads.first[:messages].first[:content].first[:text])

      assert message
      assert_operator body.length, :>, ConversationSession::MAX_MSG_LENGTH
      assert_operator body.length, :<, ConversationSession::USER_TEXT_MAX_CHARS
      assert_equal body, sent["turn"]
      assert_equal "COLA_LARGA", sent["turn"][start...finish]
      assert_not_equal "COLA_LARGA", sent["turn"][0...10]
      assert_not_includes message["content"], "COLA_LARGA"
      assert_equal "COLA_LARGA", Rag::AnswerContract.reconstruct(reply, session)
      assert_equal start, reply["a"]
      assert_equal finish, reply["b"]
    end
  end

  test "spontaneous facts on the second VF5 turn stay observations and leave q1.p1 open" do
    with_flags do
      session = boot_session(T1, SLOW_OBSERVATION)
      episode = publish(session, LED_STATUS_QUESTION)
      before = episode.replies.size
      facts = [ "Fue solo la primera apertura", "Después volvió a abrir y cerrar como antes" ]
      session.record_user_turn!(
        T2, user_id: @user.id, correlation_id: "query:t2-open-#{SecureRandom.hex(2)}",
        interpreter_client: tool_client("follow_up", facts, part_replies: [])
      )
      report = session.last_answer_report
      stored = reload_episode(session)
      texts = stored.observations.pluck("text")

      assert_equal "q1", episode.pending_question["id"]
      assert_equal "p1", part_id(episode, "main")
      assert_includes texts, SLOW_OBSERVATION
      assert_includes texts, facts[0]
      assert_includes texts, facts[1]
      assert_equal before, stored.replies.size
      assert_empty report["stored"]
      assert_empty report["refused"]
      assert_equal "empty", report["field"]
      assert_nil Rag::AnswerContract.part_state(stored, "p1")
      assert_includes Rag::AnswerContract.open_parts(stored).pluck("id"), "p1"
      assert_equal "q1", stored.pending_question["id"]
      assert_equal LED_STATUS_QUESTION, stored.pending_question["question"]
    end
  end

  test "a synthetic first opening answer is in the next plan context" do
    with_flags do
      session = boot_session(T1, "la puerta abrió muy despacio")
      episode = publish(session, SLOW)
      answer(session, T2, [ reply_for(episode, part_id(episode, "main"), "complete") ])
      stored = reload_episode(session)
      prepared = Rag::CompanionPlan.prepare(
        raw_question: "¿Qué sigue?", chunks: [ chunk ], episode: stored, session: session.reload, correlation_id: "query:next"
      )
      context = SessionContextBuilder.companion_context(session, episode: stored)

      assert_equal "complete", Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
      assert_includes prepared.user, "Fue solo la primera apertura"
      assert_match(/q1\.p1.*complete/, prepared.user)
      assert_includes context, "Fue solo la primera apertura"
      assert_includes context, T2
    end
  end

  test "a question removed before publication is not stored" do
    pending = {
      "type" => "documented_context",
      "question" => MAIN,
      "targets" => [ target("Válvula.") ]
    }

    assert_nil Rag::PendingQuestion.presented(pending, "La bomba no arranca.")
  end

  test "the version is chosen when the episode opens and a later turn cannot change it" do
    with_flags do
      session = ConversationSession.create!(
        identifier: "web:contract-#{SecureRandom.hex(3)}",
        channel: "web",
        expires_at: 1.hour.from_now,
        user: @user,
        account: @account,
        active_episode: {},
        conversation_history: []
      )
      client = tool_client("report", [ "El conjunto no responde." ])
      events = Rag::ValidationCapture.capture do
        session.record_user_turn!(
          "El conjunto no responde.",
          user_id: @user.id,
          correlation_id: "query:select-#{SecureRandom.hex(2)}",
          interpreter_client: client,
          answer_contract: Rag::AnswerContract::VERSION
        )
      end
      selected = events.find { |event| event["kind"] == "answer_contract" }
      request = events.find { |event| event["kind"] == "interpreter_request" }
      stored = session.reload.active_episode

      assert_equal "prepare", selected["stage"]
      assert_equal "contract", selected["result"]
      assert_equal 1, selected["qc"]
      assert_equal stored["episode_id"], selected["episode_id"]
      assert_operator selected["sequence"], :<, request["sequence"]
      assert_nil client.input["qc"]
      assert_equal 1, stored["qc"]
      assert_equal({ "q" => 0, "p" => 0, "r" => 0 }, stored["id_seq"])

      session.record_user_turn!(
        "Sigue igual.",
        user_id: @user.id,
        correlation_id: "query:keep-#{SecureRandom.hex(2)}",
        interpreter_client: tool_client("report", []),
        answer_contract: nil
      )

      assert_equal 1, session.reload.active_episode["qc"]
    end
  end

  test "an existing legacy episode stays legacy when a later turn asks for the new contract" do
    with_flags do
      session = boot_legacy
      events = Rag::ValidationCapture.capture do
        session.record_user_turn!(
          "Sigue igual.",
          user_id: @user.id,
          correlation_id: "query:stay-#{SecureRandom.hex(2)}",
          interpreter_client: tool_client("report", []),
          answer_contract: Rag::AnswerContract::VERSION
        )
      end
      stored = session.reload.active_episode

      assert_nil events.find { |event| event["kind"] == "answer_contract" }
      assert_not stored.key?("qc")
      assert_not stored.key?("id_seq")
      assert_not stored.key?("replies")
    end
  end

  test "the application opens the current contract before the interpreter and publishing keeps it" do
    with_flags do
      session = ConversationSession.create!(
        identifier: "web:default-#{SecureRandom.hex(3)}",
        channel: "web",
        expires_at: 1.hour.from_now,
        user: @user,
        account: @account,
        active_episode: {},
        conversation_history: []
      )
      events = Rag::ValidationCapture.capture do
        session.record_user_turn!(
          "El conjunto no responde.",
          user_id: @user.id,
          correlation_id: "query:default-open-#{SecureRandom.hex(2)}",
          interpreter_client: tool_client("report", [ "El conjunto no responde." ])
        )
      end
      selected = events.find { |event| event["kind"] == "answer_contract" }
      request = events.find { |event| event["kind"] == "interpreter_request" }
      stored = session.reload.active_episode

      assert_equal "contract", selected["result"]
      assert_equal 1, selected["qc"]
      assert_equal "prepare", selected["stage"]
      assert_operator selected["sequence"], :<, request["sequence"]
      assert_equal 1, stored["qc"]
      assert_equal selected["episode_id"], stored["episode_id"]

      published = publish(session, MAIN)
      reloaded = reload_episode(session)

      assert_equal 1, published.qc
      assert_equal 1, reloaded.qc
      assert_equal stored["episode_id"], reloaded.episode_id
      assert_equal MAIN, reloaded.pending_question["question"]
    end
  end

  test "legacy answers keep their labels and an unmarked episode has no contract" do
    episode = Rag::ActiveEpisode.open(correlation_id: "synthetic", now: Time.current, contract: nil)
    target = target("Piloto.")
    episode.append_observation!(
      "El técnico no lo distinguió.",
      correlation_id: "c1",
      answers: { "q" => "¿Está el piloto?", "t" => [ target ], "r" => "unknown", "contract" => "ref" }
    )
    episode.append_observation!(
      "El piloto está encendido.",
      correlation_id: "c2",
      answers: { "q" => "¿Está el piloto?", "t" => [ target ], "r" => "yes" }
    )
    episode.append_observation!(
      "No consta el estado.",
      correlation_id: "c3",
      answers: { "q" => "¿Está el piloto?", "t" => [ target ], "r" => "unknown" }
    )
    block = Rag::CompanionCaseFacts.build(episode).prompt_block
    stored = episode.to_h

    assert_includes block, "«El técnico no lo distinguió»"
    assert_includes block, "«sí»"
    assert_includes block, "«no sé»"
    assert_not stored.key?("qc")
    assert_not stored.key?("replies")
    selected = Rag::ActiveEpisode.open(correlation_id: "synthetic", now: Time.current)
    assert_equal 1, selected.to_h["qc"]
  end

  # Stage 1 of docs/field_companion/DISENO_FIELD_COMPANION_20261119.md.
  test "the check outcome says what the technician settled and reads the same after a reload" do
    with_flags do
      with_outcome("true") do
        session = boot_session(T1, "la puerta abrió muy despacio")
        episode = publish(session, SLOW)
        answer(session, T2, [ reply_for(episode, part_id(episode, "main"), "complete") ], correlation_id: "query:cid-1")
        stored = reload_episode(session)
        outcome = Rag::CheckOutcome.new(episode: stored, session: session.reload, correlation_id: "query:cid-1")

        assert outcome.settled_this_turn?
        assert_equal "complete", outcome.active.first.state
        assert_equal "r1", outcome.active.first.reply_id
        lines = outcome.lines
        assert_equal Rag::CheckOutcome::HEADING, lines.first
        assert lines.any? { |line| line.start_with?(Rag::CheckOutcome::ACTIVE_PREFIX) && line.include?("q1.p1") && line.include?("r1") }
        assert_equal lines, Rag::CheckOutcome.context_lines(stored, session, correlation_id: "query:cid-1")
        assert_equal outcome.to_trace, Rag::CheckOutcome.new(episode: reload_episode(session), session: session.reload, correlation_id: "query:cid-1").to_trace
      end
    end
  end

  test "a later turn reads the settled check as closed with its reply id" do
    with_flags do
      with_outcome("true") do
        session = boot_session(T1, "la puerta abrió muy despacio")
        episode = publish(session, SLOW)
        answer(session, T2, [ reply_for(episode, part_id(episode, "main"), "complete") ], correlation_id: "query:cid-1")
        outcome = Rag::CheckOutcome.new(episode: reload_episode(session), session: session.reload, correlation_id: "query:cid-2")

        assert_not outcome.answered_this_turn?
        assert_equal 1, outcome.closed.size
        assert_equal "r1", outcome.closed.first.reply_id
        assert outcome.lines.any? { |line| line.include?("q1.p1") && line.include?("complete (r1)") }
      end
    end
  end

  test "a part the technician cannot give is stated and not asked again" do
    with_flags do
      with_outcome("true") do
        session = boot_session
        episode = publish(session, MAIN)
        text = "No puedo verificar la válvula 4."
        answer(session, text, [ reply_for(episode, part_id(episode, "main"), "unknown") ], correlation_id: "query:cid-u")
        outcome = Rag::CheckOutcome.new(episode: reload_episode(session), session: session.reload, correlation_id: "query:cid-u")

        assert outcome.settled_this_turn?
        assert outcome.lines.any? { |line| line.include?("no puede aportarla (unknown") && line.include?("No la repitas") }
      end
    end
  end

  test "the flag off keeps the contract context lines" do
    with_flags do
      with_outcome("false") do
        session = boot_session(T1, "la puerta abrió muy despacio")
        episode = publish(session, SLOW)
        answer(session, T2, [ reply_for(episode, part_id(episode, "main"), "complete") ])
        stored = reload_episode(session)
        lines = Rag::CheckOutcome.context_lines(stored, session.reload)

        assert_equal Rag::AnswerContract.context_lines(stored, session), lines
        assert_not_includes lines, Rag::CheckOutcome::HEADING
        assert_nil session.reload.check_outcome
      end
    end
  end

  test "the session keeps the outcome and emits the check_outcome event only with the flag" do
    with_flags do
      with_outcome("true") do
        session = boot_session(T1, "la puerta abrió muy despacio")
        episode = publish(session, SLOW)
        events = Rag::ValidationCapture.capture do
          answer(session, T2, [ reply_for(episode, part_id(episode, "main"), "complete") ], correlation_id: "query:cid-e")
        end
        event = events.find { |item| item["kind"] == "check_outcome" }

        assert event
        assert_equal true, event["settled_this_turn"]
        assert_equal "query:cid-e", event["correlation_id"]
        assert_equal "complete", event["active"].first["state"]
        assert_equal true, session.check_outcome.settled_this_turn?
        delta = events.find { |item| item["kind"] == "episode_delta" && item.dig("replies", "added") }
        assert_equal [ "r1:q1.p1:complete:query:cid-e" ], delta.dig("replies", "added")
      end
      with_outcome("false") do
        session = boot_session(T1, "la puerta abrió muy despacio")
        episode = publish(session, SLOW)
        events = Rag::ValidationCapture.capture do
          answer(session, T2, [ reply_for(episode, part_id(episode, "main"), "complete") ])
        end

        assert_empty events.select { |item| item["kind"] == "check_outcome" }
        assert events.none? { |item| item["kind"] == "episode_delta" && item.key?("replies") }
      end
    end
  end

  test "the next check note stops the inertia only on the turn the active check was settled" do
    with_flags do
      with_outcome("true") do
        session = boot_session(T1, "la puerta abrió muy despacio")
        episode = publish(session, SLOW)
        answer(session, T2, [ reply_for(episode, part_id(episode, "main"), "complete") ], correlation_id: "query:cid-n")
        settled = Rag::CheckOutcome.new(episode: reload_episode(session), session: session.reload, correlation_id: "query:cid-n")
        quiet = Rag::CheckOutcome.new(episode: reload_episode(session), session: session, correlation_id: "query:cid-later")
        note = ->(turn, outcome) { Rag::CompanionDirectAnswer.send(:referral_note, turn, outcome: outcome) }

        assert_nil note.call(3, settled)
        assert_includes note.call(4, settled), "no pidas la siguiente comprobación por inercia"
        assert_includes note.call(4, quiet), "indica la siguiente comprobación respaldada"
        assert_includes note.call(4, nil), "indica la siguiente comprobación respaldada"
      end
    end
  end

  test "the intervention note asks for the likeliest explanation once, only with an outcome" do
    with_flags do
      with_outcome("true") do
        session = boot_session(T1, "la puerta abrió muy despacio")
        outcome = Rag::CheckOutcome.new(episode: reload_episode(session), session: session, correlation_id: "query:cid-i")
        build = ->(given, turn = 5) { Rag::CompanionDirectAnswer.send(:current_text, "retiré residuos y no volvió", [], turn, outcome: given) }

        with_note = build.call(outcome)
        assert_equal 1, with_note.scan("la explicación más probable del cambio").size
        assert_includes with_note, "sin darla por causa confirmada"
        assert_includes with_note, "Di qué hizo y qué observó, acotado a esa prueba"
        assert_includes with_note, "Cierra el intercambio con lo que sigue sin verificar"
        assert_includes with_note, "prevalece sobre pedir la siguiente comprobación y sobre repetir la misma prueba"
        assert_includes with_note, "sin [n]", "the reading is the model's own, not a cited step"
        assert_not_includes build.call(nil), "explicación más probable", "flag off sends no outcome and keeps the base text"
        assert_not_includes build.call(outcome, 3), "explicación más probable", "early turns keep their bytes"
      end
    end
  end

  CLOSING = "**Lectura:** Tras retirar los residuos de la guía, la puerta cerró por completo y el 0102 no volvió a aparecer en tu prueba. " \
    "Lo más probable es que el cambio se deba a esa limpieza; no confirma la causa.\n\nSigue sin verificarse DCL ni DFC."
  RESIDUE_REPORT = "Encontré residuos en la guía y los retiré. Después la puerta cerró por completo y el 0102 no volvió a aparecer durante la prueba. " \
    "No llegamos a verificar DCL ni DFC"
  DFC_REPORT = "Confirmo en la maniobra del piso 3 que el LED DFC se encendió y se mantuvo encendido al quedar cerrada"

  test "an exchange closed without a question leaves no pending, and a later DFC reading is recorded without one" do
    with_flags do
      with_outcome("true") do
        session = boot_session(T1, SLOW_OBSERVATION)
        episode = publish(session, SLOW)
        answer(
          session, RESIDUE_REPORT, [ reply_for(episode, part_id(episode, "main"), "complete") ],
          observations: [ "Encontré residuos en la guía y los retiré", "Después la puerta cerró por completo" ],
          checks: [ { "subject" => "No llegamos a verificar DCL ni DFC", "status" => "not_done", "result" => nil } ],
          correlation_id: "query:cid-t5"
        )
        assert_nil Rag::PendingQuestion.from_publication(CLOSING, locale: :es), "a closing text asks nothing"
        session.record_assistant_turn!(
          CLOSING, user_id: @user.id, correlation_id: "query:pub-close",
          pending_question: Rag::PendingQuestion.from_publication(CLOSING, locale: :es),
          expected_episode_id: reload_episode(session).episode_id
        )
        closed = reload_episode(session)
        assert_nil closed.pending_question, "nothing waits after the close"
        assert_empty Rag::AnswerContract.open_parts(closed)

        answer(session, DFC_REPORT, observations: [ "el LED DFC se encendió y se mantuvo encendido al quedar cerrada" ],
          correlation_id: "query:cid-t6")
        recorded = reload_episode(session)
        assert_includes recorded.observations.pluck("text"), "el LED DFC se encendió y se mantuvo encendido al quedar cerrada"
        assert_nil recorded.pending_question

        outcome = Rag::CheckOutcome.new(episode: recorded, session: session.reload, correlation_id: "query:cid-t6")
        assert_equal [ "No llegamos a verificar DCL ni DFC" ], outcome.unverified.map(&:text)
        assert_empty outcome.open_parts
      end
    end
  end

  test "an unanswered pending that the closing publication does not show is cleared; a partial one and an asking turn keep it" do
    with_flags do
      with_outcome("true") do
        # Unanswered, and the technician reported a test result this turn: nothing waits.
        session = boot_session(T1, SLOW_OBSERVATION)
        publish(session, SLOW)
        answer(session, RESIDUE_REPORT, :omit, observations: [ "Encontré residuos en la guía y los retiré" ],
          checks: [ { "subject" => "No llegamos a verificar DCL ni DFC", "status" => "not_done", "result" => nil } ], correlation_id: "query:cid-t5")
        assert_equal SLOW, reload_episode(session).pending_question["question"], "the report alone does not answer it"
        close(session, "query:cid-t5")
        assert_nil reload_episode(session).pending_question

        # A part answered only in part is still owed.
        partial = boot_session(T1, SLOW_OBSERVATION)
        episode = publish(partial, SLOW)
        answer(partial, "Solo un tramo", [ reply_for(episode, part_id(episode, "main"), "partial") ], correlation_id: "query:cid-p")
        close(partial, "query:cid-p")
        assert_equal SLOW, reload_episode(partial).pending_question["question"]

        # The publication shows the question again: it stays.
        shown = boot_session(T1, SLOW_OBSERVATION)
        publish(shown, SLOW)
        answer(shown, RESIDUE_REPORT, :omit, observations: [ "Encontré residuos en la guía y los retiré" ],
          checks: [ { "subject" => "No llegamos a verificar DCL ni DFC", "status" => "not_done", "result" => nil } ], correlation_id: "query:cid-s")
        close(shown, "query:cid-s", text: "#{CLOSING}\n\n#{SLOW}")
        assert_equal SLOW, reload_episode(shown).pending_question["question"]

        # A plain reading, with no test result, leaves the pending owed.
        reading = boot_session(T1, SLOW_OBSERVATION)
        publish(reading, SLOW)
        answer(reading, "El valor es 2,5", :omit, observations: [ "El valor es 2,5" ], correlation_id: "query:cid-r")
        close(reading, "query:cid-r")
        assert_equal SLOW, reload_episode(reading).pending_question["question"]

        # A turn that reported nothing leaves the pending for the technician to answer.
        asked = boot_session(T1, SLOW_OBSERVATION)
        publish(asked, SLOW)
        answer(asked, "¿Qué es DCL?", :omit, observations: [], correlation_id: "query:cid-q")
        close(asked, "query:cid-q")
        assert_equal SLOW, reload_episode(asked).pending_question["question"]
      end
    end
  end

  test "a check published without a source is stored with no targets and a settled answer closes it" do
    with_flags do
      with_outcome("true") do
        session = boot_session(T1, "la puerta abrió muy despacio")
        episode = reload_episode(session)
        pending = Rag::PendingQuestion.from_publication("Revisa el fusible. #{SLOW}", locale: :es)
        assert_equal [], pending["targets"]

        session.record_assistant_turn!(
          "Revisa el fusible. #{SLOW}", user_id: @user.id, correlation_id: "query:pub-x",
          pending_question: pending, expected_episode_id: episode.episode_id
        )
        published = reload_episode(session)
        assert_equal SLOW, published.pending_question["question"]
        assert_equal [], published.pending_question["targets"]
        assert published.pending_question["id"].present?

        answer(session, T2, [ reply_for(published, part_id(published, "main"), "complete") ])
        settled = reload_episode(session)
        assert_empty Rag::AnswerContract.open_parts(settled)
        assert_equal "complete", Rag::AnswerContract.part_state(settled, part_id(settled, "main"))
      end
    end
  end

  test "a photo turn installs the published pending only with the flag, like a text turn" do
    with_flags do
      session = boot_session(T1, "la puerta abrió muy despacio")
      pending = Rag::PendingQuestion.from_publication("Mira la foto. #{SLOW}", locale: :es)
      # The context is a private snapshot: CloseTurn is what persists it.
      with_outcome("false") do
        context = FieldCases::TurnContext.find(session.id)
        before = context.active_episode.deep_dup
        context.install_published_pending!(pending, correlation_id: "query:photo-off")
        assert_equal before, context.active_episode
      end

      with_outcome("true") do
        context = FieldCases::TurnContext.find(session.id)
        context.instance_variable_set(:@case_episode_id, reload_episode(session).episode_id)
        context.install_published_pending!(pending, correlation_id: "query:photo-on")
        stored = Rag::ActiveEpisode.parse(context.active_episode)
        assert_equal SLOW, stored.pending_question["question"]
        assert_equal [], stored.pending_question["targets"]
        assert_equal [ "p1" ], stored.pending_question["parts"].pluck("id")
      end
    end
  end

  test "a photo turn that asks nothing settles an answered pending like a text turn, and keeps an open one" do
    with_flags do
      with_outcome("true") do
        session = boot_session(T1, "la puerta abrió muy despacio")
        episode = reload_episode(session)
        pending = Rag::PendingQuestion.from_publication("Revisa el fusible. #{SLOW}", locale: :es)
        session.record_assistant_turn!(
          "Revisa el fusible. #{SLOW}", user_id: @user.id, correlation_id: "query:pub-photo",
          pending_question: pending, expected_episode_id: episode.episode_id
        )

        open_context = FieldCases::TurnContext.find(session.id)
        open_context.instance_variable_set(:@case_episode_id, reload_episode(session).episode_id)
        open_context.install_published_pending!(nil, correlation_id: "query:photo-open", text: "Foto revisada.")
        assert_equal SLOW, Rag::ActiveEpisode.parse(open_context.active_episode).pending_question["question"]

        published = reload_episode(session)
        answer(session, T2, [ reply_for(published, part_id(published, "main"), "complete") ])
        context = FieldCases::TurnContext.find(session.id)
        context.instance_variable_set(:@case_episode_id, reload_episode(session).episode_id)
        context.install_published_pending!(nil, correlation_id: "query:photo-none", text: "Foto revisada.")

        assert_nil Rag::ActiveEpisode.parse(context.active_episode).pending_question
      end
    end
  end

  test "a clarification payload with no targets is still not a documented question" do
    assert_nil Rag::PendingQuestion.coerce("type" => "documented_context", "question" => MAIN, "targets" => [])
    assert_equal [], Rag::PendingQuestion.coerce_stored("type" => "documented_context", "question" => MAIN, "targets" => [])["targets"]
    assert_nil Rag::PendingQuestion.coerce_stored("type" => "documented_context", "question" => MAIN)
  end

  # Stage 2. missing is the interpreter's own words for what the part still
  # asks. It is read, traced, and never stored or shown to the generator.
  MISSING = "si la siguiente apertura fue normal"

  def partial_turn(session, correlation_id:, missing: MISSING)
    episode = reload_episode(session)
    row = reply_for(episode, part_id(episode, "main"), "partial")
    row["missing"] = missing unless missing == :omit
    events = Rag::ValidationCapture.capture { answer(session, T2, [ row ], correlation_id: correlation_id) }
    [ events, reload_episode(session) ]
  end

  test "missing is accepted with a partial reply and the reply is stored as it always was" do
    with_flags do
      with_outcome("true") do
        with_missing = boot_session(T1, "la puerta abrió muy despacio")
        publish(with_missing, SLOW)
        _, stored = partial_turn(with_missing, correlation_id: "query:cid-m")
        without = boot_session(T1, "la puerta abrió muy despacio")
        publish(without, SLOW)
        _, plain = partial_turn(without, correlation_id: "query:cid-m", missing: :omit)

        assert_equal "partial", Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
        assert_equal plain.replies, stored.replies
        assert stored.replies.none? { |row| row.key?("missing") }
      end
    end
  end

  test "missing is traced by reply id and stays out of the generator block, which still names the reply id" do
    with_flags do
      with_outcome("true") do
        session = boot_session(T1, "la puerta abrió muy despacio")
        publish(session, SLOW)
        events, stored = partial_turn(session, correlation_id: "query:cid-m")
        outcome = Rag::CheckOutcome.new(
          episode: stored, session: session.reload, correlation_id: "query:cid-m",
          report: { "missing" => { "r1" => MISSING } }
        )
        event = events.find { |item| item["kind"] == "check_outcome" }

        assert_equal({ "r1" => MISSING }, event["missing"])
        assert_equal({ "r1" => MISSING }, outcome.to_trace["missing"])
        block = outcome.lines.join("\n")
        assert_includes block, "(r1)"
        assert_not_includes block, "siguiente apertura"
        assert_equal outcome.lines, Rag::CheckOutcome.new(episode: stored, session: session, correlation_id: "query:cid-m").lines
        assert_not Rag::CheckOutcome.new(episode: stored, session: session, correlation_id: "query:cid-m").to_trace.key?("missing")
      end
    end
  end

  test "a missing that is not a string is dropped and the reply stays valid" do
    with_flags do
      with_outcome("true") do
        session = boot_session(T1, "la puerta abrió muy despacio")
        publish(session, SLOW)
        events, stored = partial_turn(session, correlation_id: "query:cid-m", missing: { "x" => 1 })

        assert_equal "partial", Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
        assert_nil events.find { |item| item["kind"] == "check_outcome" }["missing"]
      end
    end
  end

  test "with FIELD_CHECK_OUTCOME=false a reply carrying missing is refused as an unknown key, as before" do
    with_flags do
      with_outcome("false") do
        session = boot_session(T1, "la puerta abrió muy despacio")
        publish(session, SLOW)
        _, stored = partial_turn(session, correlation_id: "query:cid-m")

        assert_empty stored.replies
      end
    end
  end

  TRIPLE = "¿La puerta cierra del todo, el LED queda fijo y el código no reaparece?"

  # Doubles of what an interpreter that follows the guidance returns, one per
  # kind of turn a three-criteria check can get. Ruby stores the state, and the
  # contract reads settled and closes_clean from it. No brand.
  test "a three-criteria check: complete, paraphrased partial, ambiguous yes, unfavorable, contradiction, other maneuver and implication" do
    with_flags do
      with_outcome("true") do
        cases = [
          [ "complete", "Cierra del todo, el LED queda fijo y el código no reaparece.", "complete", nil, true, true ],
          [ "paraphrased partial", "Se cerró bien y la luz quedó firme.", "partial", "si el código reaparece", false, false ],
          [ "ambiguous yes", "Sí.", "partial", "cuál de las tres comprobaciones", false, false ],
          [ "unfavorable", "No cierra del todo y el LED parpadea.", "complete", nil, true, true ],
          [ "contradiction", "Cierra del todo. No, no cierra del todo.", "contradictory", "cuál de las dos respuestas vale", false, false ],
          [ "implication", "Todo normal desde el corte.", "complete", nil, true, true ],
          [ "other maneuver", "Con la puerta de cabina abierta no pasa nada.", nil, nil, false, false ]
        ]
        cases.each do |label, text, state, missing, settled, clean|
          session = boot_session(T1, "la puerta abrió muy despacio")
          episode = publish(session, TRIPLE)
          rows = state ? [ reply_for(episode, part_id(episode, "main"), state).merge(missing ? { "missing" => missing } : {}) ] : :omit
          answer(session, text, rows, observations: state ? [] : [ text ], correlation_id: "query:cid-x")
          stored = reload_episode(session)
          outcome = Rag::CheckOutcome.new(episode: stored, session: session.reload, correlation_id: "query:cid-x")

          actual = Rag::AnswerContract.part_state(stored, part_id(stored, "main"))
          state ? assert_equal(state, actual, label) : assert_nil(actual, label)
          assert_equal settled, outcome.settled_this_turn?, label
          assert_equal clean, outcome.closes_clean?, label
          assert_equal state.nil?, outcome.active.empty?, label
        end
      end
    end
  end

  test "a correction replaces the reply it names, and the check closes clean with the corrected state" do
    with_flags do
      with_outcome("true") do
        session = boot_session(T1, "la puerta abrió muy despacio")
        episode = publish(session, TRIPLE)
        main = part_id(episode, "main")
        answer(session, "Cierra del todo.", [ reply_for(episode, main, "partial", nil, nil).merge("missing" => "LED y código") ], correlation_id: "query:cid-1")
        first = reload_episode(session)
        assert_equal "partial", Rag::AnswerContract.part_state(first, main)

        fix = reply_for(first, main, "complete", nil, nil, supersedes: [ "r1" ])
        answer(session, "Corrijo: cierra del todo, el LED queda fijo y el código no reaparece.", [ fix ], correlation_id: "query:cid-2")
        stored = reload_episode(session)
        outcome = Rag::CheckOutcome.new(episode: stored, session: session.reload, correlation_id: "query:cid-2")

        assert_equal "complete", Rag::AnswerContract.part_state(stored, main)
        assert outcome.closes_clean?
      end
    end
  end

  test "the interpreter request offers missing and the coverage guidance only with the flag on" do
    with_flags do
      sent = lambda do |flag|
        with_outcome(flag) do
          session = boot_session(T1, "la puerta abrió muy despacio")
          episode = publish(session, SLOW)
          client = tool_client("report", [], part_replies: [ reply_for(episode, part_id(episode, "main"), "partial") ])
          session.record_user_turn!(T2, user_id: @user.id, correlation_id: "query:cid-s", interpreter_client: client)
          client.payloads.last
        end
      end
      on = sent.call("true")
      off = sent.call("false")
      items = ->(params) { params.dig(:tool_config, :tools, 0, :tool_spec, :input_schema, :json, :properties, :part_replies, :items) }

      assert_equal Rag::TurnInterpreter::PROMPT, off[:system].sole[:text]
      assert_not_includes items.call(off)[:properties].keys, :missing
      assert_includes on[:system].sole[:text], Rag::TurnInterpreter::PART_REPLY_GUIDANCE
      assert on[:system].sole[:text].start_with?(Rag::TurnInterpreter::PROMPT)
      assert_equal({ type: "string", maxLength: 160 }, items.call(on)[:properties][:missing])
      assert_not_includes items.call(on)[:required], "missing"
    end
  end

  private

  def with_outcome(value)
    previous = ENV["FIELD_CHECK_OUTCOME"]
    ENV["FIELD_CHECK_OUTCOME"] = value
    yield
  ensure
    ENV["FIELD_CHECK_OUTCOME"] = previous
  end

  def with_flags
    previous_mode = ENV["HAIKU_QUERY_ANALYSIS_MODE"]
    previous_episode = ENV["FIELD_COMPANION_EPISODE_ENABLED"]
    ENV["HAIKU_QUERY_ANALYSIS_MODE"] = "owner"
    ENV["FIELD_COMPANION_EPISODE_ENABLED"] = "true"
    assert_no_enqueued_jobs only: TrackBedrockQueryJob do
      yield
    end
  ensure
    ENV["HAIKU_QUERY_ANALYSIS_MODE"] = previous_mode
    ENV["FIELD_COMPANION_EPISODE_ENABLED"] = previous_episode
  end

  # The new contract is selected only on the call that opens the episode.
  def boot_session(text = "El conjunto no responde.", observation = text)
    start_session(text, observation, answer_contract: Rag::AnswerContract::VERSION)
  end

  def boot_legacy(text = "El conjunto no responde.", observation = text)
    start_session(text, observation, answer_contract: nil)
  end

  def start_session(text, observation, answer_contract: :omit)
    session = ConversationSession.create!(
      identifier: "web:contract-#{SecureRandom.hex(3)}",
      channel: "web",
      expires_at: 1.hour.from_now,
      user: @user,
      account: @account,
      active_episode: {},
      conversation_history: []
    )
    options = {
      user_id: @user.id,
      correlation_id: "query:boot-#{SecureRandom.hex(2)}",
      interpreter_client: tool_client("report", [ observation ])
    }
    options[:answer_contract] = answer_contract unless answer_contract == :omit
    session.record_user_turn!(text, **options)
    session
  end

  def publish(session, question, shown: nil)
    episode = reload_episode(session)
    payload = {
      "type" => "documented_context",
      "question" => question,
      "targets" => [ target("Primera apertura.") ]
    }
    if shown
      payload["shown"] = { "question" => shown, "targets" => [ target("Aclaración.") ] }
    end
    session.record_assistant_turn!(
      [ question, shown ].compact.join(" "),
      user_id: @user.id, correlation_id: "query:pub-#{SecureRandom.hex(2)}",
      pending_question: payload, expected_episode_id: episode.episode_id
    )
    reload_episode(session)
  end

  def answer(session, text, replies = :omit, observations: [], correlation_id: nil, checks: :omit)
    session.record_user_turn!(
      text, user_id: @user.id, correlation_id: correlation_id || "query:ans-#{SecureRandom.hex(2)}",
      interpreter_client: tool_client("report", observations, part_replies: quote_replies(replies, text), checks: checks)
    )
  end

  # A published part needs a quote. A short turn is that quote. A declared
  # reply keeps the quote its helper already set, including none.
  def quote_replies(replies, text)
    return replies unless replies.is_a?(Array)
    return replies if text.length > Rag::ActiveEpisode::MAX_OBSERVATION_CHARS

    replies.map { |row|
      next row unless row.is_a?(Hash)
      next row if row.key?("quote") || row["part_id"].nil?

      row.merge("quote" => text)
    }
  end

  # The closing publication of a turn: same correlation id as the technician's.
  def close(session, correlation_id, text: CLOSING)
    session.record_assistant_turn!(
      text, user_id: @user.id, correlation_id: correlation_id,
      pending_question: Rag::PendingQuestion.from_publication(text, locale: :es),
      expected_episode_id: reload_episode(session).episode_id
    )
  end

  def persisted_bytes(session)
    JSON.generate(session.reload.active_episode).bytesize
  end

  def reply_for(episode, part, state, text = nil, clause = nil, supersedes: nil)
    row = {
      "question_id" => episode.pending_question["id"],
      "part_id" => part,
      "state" => state
    }
    row["quote"] = clause if text && clause
    row["supersedes"] = supersedes if supersedes
    row
  end

  def span_for(text, clause)
    start = text.index(clause)
    flunk("missing clause #{clause.inspect}") if start.nil?

    [ start, start + clause.length ]
  end

  def part_id(episode, role)
    episode.pending_question["parts"].find { |part| part["role"] == role }["id"]
  end

  def reload_episode(session)
    Rag::ActiveEpisode.parse(session.reload.active_episode)
  end

  def pending_payload(episode, session = nil)
    interpreter = Rag::TurnInterpreter.allocate
    interpreter.instance_variable_set(:@episode, episode)
    interpreter.instance_variable_set(:@session, session)
    interpreter.send(:pending_payload)
  end

  def target(item)
    {
      "item" => item,
      "document_key" => "s3://synthetic/contract.txt",
      "filename" => "contract.txt",
      "page" => "8"
    }
  end

  def chunk
    {
      content: "• Primera apertura.\nLas puertas se abren despacio en la primera operación.\n– Comprobar si la válvula 4 está abierta.\n",
      metadata: {
        "page_number" => "8",
        "original_source_uri" => "s3://synthetic/contract.txt",
        "filename" => "contract.txt"
      },
      identity_applicability: "compatible"
    }
  end

  # The clarification's own words have to be in the source. Otherwise the
  # existing lexical gate rejects that open part before this guard is visible.
  def scope_chunk
    <<~TEXT
      • Primera apertura.
      – Comprobar si la válvula 4 está abierta.
      • Tensión del borne 12.
      La tensión en el borne 12 se mide en voltios.
    TEXT
  end

  def contact_chunk
    <<~TEXT
      • Contacto de re-apertura.
      Para activar la señal hay que cerrar el contacto entre 21 y 23.
      • Tensión de la entrada 23.
      La tensión de la entrada 23 se mide en voltios.
    TEXT
  end

  def declared_reply(episode, text, clause, state: "unknown")
    row = {
      "question_id" => episode.pending_question["id"],
      "part_id" => nil,
      "state" => state
    }
    row["quote"] = clause if clause
    row
  end

  def review_scope(session, question, content, item, part_ref: :omit, links: [])
    stored = reload_episode(session)
    source = chunk.merge(content: content)
    prepared = Rag::CompanionPlan.prepare(
      raw_question: question, chunks: [ source ], episode: stored, session: session,
      correlation_id: "query:scope-#{SecureRandom.hex(2)}"
    )
    about = prepared.statements.statements.find { |row| row.kind == "item" && row.text == item }
    flunk("missing item #{item}") unless about

    plan = { "links" => links, "steps" => [], "question" => question, "question_about" => [ about.id ] }
    plan["part_ref"] = part_ref unless part_ref == :omit
    checked = Rag::CompanionPlanCheck.call(
      plan, facts: prepared.facts, statements: prepared.statements, turns: []
    )
    text = Rag::CompanionPlanRender.call(checked, facts: prepared.facts, statements: prepared.statements)
    [ checked, text ]
  end

  def check_again(session, question, part_ref: nil, question_ref: nil)
    stored = reload_episode(session)
    source = chunk
    wording = CLARIFICATION.delete_prefix("¿").delete_suffix("?")
    source = source.merge(content: "#{source[:content]}#{wording}.\n")
    facts = Rag::CompanionCaseFacts.build(stored, session: session)
    prepared = Rag::CompanionPlan.prepare(
      raw_question: question, chunks: [ source ], episode: stored, session: session,
      correlation_id: "query:again-#{SecureRandom.hex(2)}"
    )
    plan = { "links" => [], "steps" => [], "question" => question, "question_about" => [] }
    plan["part_ref"] = part_ref if part_ref
    plan["question_ref"] = question_ref if question_ref
    Rag::CompanionPlanCheck.call(plan, facts: facts, statements: prepared.statements, turns: [])
  end

  def plan_result(question)
    Rag::CompanionPlanCheck::Result.new(
      links: [], steps: [], question: question, rejections: [], associations: [],
      confirmed_items: {}, question_targets: [], limits: [], omissions: [],
      question_scope: nil, question_role: nil, question_fidelity: nil, applicability: nil
    )
  end

  def tool_client(move, observations, part_replies: :omit, target: nil, checks: :omit)
    input = {
      "move" => move,
      "assertions" => [],
      "observations" => observations,
      "pending_resolution" => nil,
      "clarification_target" => target
    }
    input["part_replies"] = part_replies unless part_replies == :omit
    input["checks"] = checks unless checks == :omit
    payloads = []
    client = Struct.new(:input, :payloads).new(input, payloads)
    client.define_singleton_method(:converse) do |params|
      payloads << params
      tool = Struct.new(:name, :input).new(Rag::TurnInterpreter::TOOL_NAME, input)
      block = Struct.new(:tool_use).new(tool)
      message = Struct.new(:content).new([ block ])
      output = Struct.new(:message).new(message)
      usage = Struct.new(:input_tokens, :output_tokens).new(0, 0)
      Struct.new(:output, :usage).new(output, usage)
    end
    client
  end
end
