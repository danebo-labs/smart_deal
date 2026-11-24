# frozen_string_literal: true

require "test_helper"

class Rag::DiagnosticTurnTest < ActiveSupport::TestCase
  setup { @episode = Rag::ActiveEpisode.open(correlation_id: "query:open", now: Time.current) }

  test "a negative outcome can settle a check while the original fault stays active" do
    with_check_outcome_flag("true") do
      ask("Después de cambiar el sello, ¿cómo quedó el caudal y qué pasó con el ruido del eje?")
      report = "El caudal se vino arriba. Del eje me sigue llegando el mismo traqueteo."
      evidence = "Del eje me sigue llegando el mismo traqueteo"
      perception = interpret(report, { "status" => "persists", "symptom" => evidence, "objective" => "origen del ruido restante" },
        [ reply("complete", report) ])
      outcome = store(perception, report)

      assert outcome.settled_this_turn?
      assert_equal "complete", Rag::AnswerContract.part_state(reload_episode, "p1")
      assert_equal "persists", perception.diagnosis.status
      assert_not perception.diagnosis.closes?(@episode)
      assert_includes perception.diagnosis.prompt(@episode), "origen del ruido restante"
    end
  end

  test "a necessary unknown safety check stays pending after a successful diagnostic test" do
    with_check_outcome_flag("true") do
      ask("¿El resguardo vuelve a detener el equipo al abrirse?", purpose: "safety")
      report = "Terminó la secuencia. La alarma se apagó. Todavía no lo comprobé."
      diagnosis = { "status" => "cleared_in_test", "test" => "Terminó la secuencia", "symptom" => "La alarma se apagó" }
      perception = interpret(report, diagnosis, [ reply("unknown", "Todavía no lo comprobé") ])
      store(perception, report)
      reloaded = reload_episode
      assert_equal "unknown", Rag::AnswerContract.part_state(reloaded, "p1")
      assert_not perception.diagnosis.closes?(reloaded)
      assert_equal "safety", Rag::AnswerContract.unresolved_diagnostic_checks(reloaded).sole["purpose"]

      with_owner_mode do
        state = Rag::ActiveEpisodeTurn.apply_assistant(state: reloaded, text: "La alarma se apagó durante esa prueba.", correlation_id: "query:result").state
        assert_equal "q1", state.dig("pending_question", "id")
      end
    end
  end

  test "explicit retirement preserves the older partial and the new evidence through reload" do
    with_check_outcome_flag("true") do
      ask("¿La vibración se reproduce a media carga y a carga plena?")
      first = "A media carga golpea dos veces."
      store(interpret(first, { "status" => "undetermined" }, [ reply("partial", first, "missing" => "carga plena") ]), first, cid: "query:first")
      prior_reply = @episode.replies.sole.dup
      message = "La bancada auxiliar estaba suelta. La fijé, terminó el ciclo y dejó de golpear."
      diagnosis = { "status" => "cleared_in_test", "test" => "terminó el ciclo", "symptom" => "dejó de golpear" }
      assessment = interpret(message, diagnosis,
        [ reply("obsolete", "terminó el ciclo y dejó de golpear", "reason" => "La comparación previa ya no discrimina la causa observada") ])
      outcome = store(assessment, message)
      reloaded = reload_episode

      assert_equal [ prior_reply, reloaded.replies.last ], reloaded.replies
      assert_equal %w[partial obsolete], reloaded.replies.pluck("state")
      assert_equal [ prior_reply["id"] ], reloaded.replies.last["of"]
      assert_equal "terminó el ciclo y dejó de golpear", Rag::AnswerContract.reply_slice(reloaded.replies.last, message)
      assert_not outcome.answered_this_turn?
      assert_not outcome.settled_this_turn?
      assert_equal "La comparación previa ya no discrimina la causa observada", outcome.to_trace.fetch("retirements").sole["why"]
      assert assessment.diagnosis.closes?(reloaded)

      with_owner_mode do
        state = Rag::ActiveEpisodeTurn.apply_assistant(state: reloaded, text: "El ciclo terminó y el golpe cesó en esa prueba.", correlation_id: "query:result").state
        assert_nil state["pending_question"]
      end
    end
  end

  test "completing a contextual partial keeps its history without leaving the resolved datum open" do
    with_check_outcome_flag("true") do
      ask("¿Giró el eje y qué hizo el indicador?")
      first = "El eje giró al primer intento."
      store(interpret(first, { "status" => "undetermined" }, [ reply("partial", first, "missing" => "estado del indicador") ]), first, cid: "query:first")
      next_report = "El indicador se quedó a oscuras."
      outcome = store(interpret(next_report, { "status" => "undetermined" }, [ reply("complete", next_report) ]), next_report)
      assert outcome.settled_this_turn?
      assert_not outcome.leaves_checks_open?
      assert_equal [ "r1" ], reload_episode.replies.last["of"]
      assert_equal %w[partial complete], reload_episode.replies.pluck("state")
    end
  end

  test "an unobserved datum cannot retire a check or authorize a new branch" do
    with_check_outcome_flag("true") do
      ask("¿En qué punto quedó la compuerta?")
      message = "La pantalla se oscureció al final."
      assessment = interpret(message, { "status" => "undetermined", "objective" => "foco del display" },
        [ reply("obsolete", "Se cerró la compuerta", "reason" => "La compuerta ya cerró") ])
      outcome = store(assessment, message)
      assert_equal "quote_not_literal", outcome.to_trace.fetch("refused").sole["reason"]

      new_field = Rag::FollowupQuestion.extract('<seguimiento origen="terreno" finalidad="diagnostic">¿Qué mostraba la pantalla?</seguimiento>')
      decision = Rag::FollowupQuestion.decide(new_field, sources: [], technician_texts: [ message ], episode: @episode, diagnosis: assessment.diagnosis)
      assert_equal "pending_check_unresolved", decision.reason
      assert_not decision.valid?

      bound = Rag::FollowupQuestion.extract('<seguimiento origen="terreno" finalidad="diagnostic" parte="q1.p1" dato="punto quedó la compuerta">¿Dónde se detuvo la compuerta?</seguimiento>')
      selected = Rag::FollowupQuestion.decide(bound, sources: [], technician_texts: [ message ], episode: @episode, diagnosis: assessment.diagnosis)
      assert_equal "pending_check_unresolved", selected.reason
      preserved = Rag::FollowupQuestion.republish_pending(@episode, sources: [], technician_texts: [ message ])
      pending = Rag::FollowupQuestion.pending(preserved.question, preserved, sources: [], locale: :es)
      assert_equal "q1", pending["id"]
      assert_equal "p1", pending.fetch("parts").sole["id"]
    end
  end

  test "a diagnostic closure needs two literal results and recognizes a missing datum" do
    with_check_outcome_flag("true") do
      message = "Ahora el aro corre. Todavía no anoté qué marcó el indicador."
      assert_not Rag::DiagnosticTurn.parse({ "status" => "cleared_in_test", "test" => "Ahora el aro corre", "symptom" => "El indicador se apagó" }, turn: message)
      diagnosis = Rag::DiagnosticTurn.parse({ "status" => "undetermined", "objective" => "lectura del indicador durante la prueba" }, turn: message)
      assert_not diagnosis.closes?(@episode)
      assert_nil diagnosis.search
      assert_equal "lectura del indicador durante la prueba", diagnosis.objective
    end
  end

  test "case 117's extra contact clause stays recorded when the technician reports a narrower electrical result" do
    with_check_outcome_flag("true") do
      ask("Con la puerta cerrada y trabada, ¿qué observó en el contacto de enganche del trinco: estaba cerrado o abierto, y cambiaba al enganchar y soltar el trinco?")
      message = "Revisé el contacto de enganche del trinco y no cerraba eléctricamente, lo ajusté. Con la puerta cerrada y trabada P28 volvió a +110 Vcc, la maniobra se completa y EA desapareció"
      assessment = interpret(message, { "status" => "cleared_in_test", "test" => "la maniobra se completa", "symptom" => "EA desapareció",
        "objective" => "estado del contacto al soltar el trinco" },
        [ reply("partial", "no cerraba eléctricamente, lo ajusté", "missing" => "Estado abierto o cerrado del contacto al enganchar y soltar el trinco") ])
      assessment.checks = [ { "subject" => "Revisé el contacto de enganche del trinco", "status" => "done", "result" => "no cerraba eléctricamente, lo ajusté" } ]
      outcome = store(assessment, message)
      assert_equal "partial", outcome.active.sole.state
      assert_not assessment.diagnosis.closes?(@episode)

      with_owner_mode do
        published = "Durante la prueba se completó la maniobra y desapareció EA."
        state = Rag::ActiveEpisodeTurn.apply_assistant(state: @episode, text: published, correlation_id: "query:result").state
        assert_equal "q1", state.dig("pending_question", "id")
        reloaded = Rag::ActiveEpisode.parse(state)
        assert_equal "partial", Rag::AnswerContract.part_state(reloaded, "p1")
      end
    end
  end

  test "a photo can republish the outstanding field question under its original ids" do
    with_check_outcome_flag("true") do
      question = "Con la puerta cerrada y enganchada, ¿el contacto de enganche del trinco quedó cerrado o abierto, según lo que observaste?"
      ask(question, purpose: "unclassified")
      message = "Con la puerta cerrada y trabada medí 0 Vcc en RA-53/P28 respecto de RA-94/A-."
      decision = Rag::FollowupQuestion.republish_pending(@episode, sources: [], technician_texts: [ message ])
      assert decision.valid?, decision.reason
      pending = Rag::FollowupQuestion.pending(decision.question, decision, sources: [], locale: :es)
      assert_equal "q1", pending["id"]
      assert_equal "p1", pending.fetch("parts").sole["id"]
      assert_nil Rag::ActiveEpisodeTurn.install_pending!(@episode, pending, "photo:result")
      assert_equal "photo:result", reload_episode.pending_question["asked_cid"]
    end
  end

  test "the secondary review refuses invented evidence and cannot retire a safety check" do
    with_check_outcome_flag("true") do
      ask("¿El resguardo vuelve a detener el equipo al abrirse?", purpose: "safety")
      message = "La alarma se apagó al terminar la secuencia."
      raw = { "move" => "report", "observations" => [ "La alarma se apagó", "la información solo aparece en el historial" ] }
      review = Rag::DiagnosticReview.new(raw: raw, turn: message, episode: @episode)
      assert_equal "La alarma se apagó", review.input(goal: nil, facts: {}).fetch("evidence")[0]
      assert_nil review.apply("answer" => "complete", "answer_ref" => -1, "status" => "undetermined")
      assert_nil review.apply("answer" => "unanswered", "status" => "cleared_in_test", "symptom_ref" => 0, "test_ref" => 99)
      assert_nil review.apply("answer" => "obsolete", "answer_ref" => 0, "status" => "undetermined", "reason" => "Supuesto descarte")
      unchanged = review.apply("answer" => "unanswered", "status" => "undetermined")
      assert_empty unchanged["part_replies"]
      assert_equal "q1", @episode.pending_question["id"]
    end
  end

  test "case 119 retains the earlier finding when its actual photo state reaches capacity" do
    with_check_outcome_flag("true") do
      capture = JSON.parse(Rails.root.join("test/fixtures/files/field_companion/thyssen_b_case119_inputs.json").read)
      state = capture.fetch("t4_reloaded")
      @episode = Rag::ActiveEpisode.parse(state, now: Time.iso8601(state.fetch("updated_at")))
      message = "Revisé el contacto de enganche del trinco y no cerraba eléctricamente, lo ajusté. Con la puerta cerrada y trabada P28 volvió a +110 Vcc, la maniobra se completa y EA desapareció"
      raw = capture.fetch("t5_interpreter")
      review = Rag::DiagnosticReview.new(raw: raw, turn: message, episode: @episode)
      indexes = review.input(goal: nil, facts: {}).fetch("evidence").invert
      reviewed = review.apply("answer" => "complete", "status" => "cleared_in_test",
        "answer_ref" => indexes.fetch("no cerraba eléctricamente"),
        "symptom_ref" => indexes.fetch("EA desapareció"), "test_ref" => indexes.fetch("la maniobra se completa"))
      perception = Rag::TurnPerception.build(reviewed, turn: message, episode: @episode, catalog: nil, viewer_account: nil)
      outcome = store(perception, message)
      reloaded = reload_episode

      assert outcome.settled_this_turn?
      assert_equal "complete", Rag::AnswerContract.part_state(reloaded, "p1")
      assert reloaded.observations.any? { |row| row["text"] == "El trinco de esa puerta está desalineado y no engancha" }
      assert reloaded.observations.any? { |row| row["correlation_id"].start_with?("photo:") && row["text"].include?("0 Vcc") }
    end
  end

  private

  def with_owner_mode
    previous = ENV["HAIKU_QUERY_ANALYSIS_MODE"]
    ENV["HAIKU_QUERY_ANALYSIS_MODE"] = "owner"
    yield
  ensure
    ENV["HAIKU_QUERY_ANALYSIS_MODE"] = previous
  end

  def ask(text, purpose: "diagnostic")
    @episode.pending_question = { "type" => "documented_context", "purpose" => purpose, "question" => text, "targets" => [] }
    Rag::AnswerContract.stamp!(@episode)
  end

  def reply(state, quote, extra = {})
    { "question_id" => "q1", "part_id" => "p1", "state" => state, "quote" => quote }.merge(extra)
  end

  def interpret(message, diagnosis, replies)
    raw = { "move" => "answer_pending", "assertions" => [], "observations" => [ message ],
            "pending_resolution" => nil, "clarification_target" => nil, "diagnosis" => diagnosis, "part_replies" => replies }
    Rag::TurnPerception.build(raw, turn: message, episode: @episode, catalog: nil, viewer_account: nil)
  end

  def store(perception, message, cid: "query:result")
    assert perception.valid, perception.invalid_reason
    decision = Rag::RoutePolicy.call(previous: @episode, perception: perception, turn: message, focus_count: 1)
    Rag::WorkContextReducer.apply!(episode: @episode, perception: perception, decision: decision, turn: message, correlation_id: cid, now: Time.current)
    Rag::CheckOutcome.new(episode: @episode, session: nil, correlation_id: cid, report: @episode.answer_report)
  end

  def reload_episode
    Rag::ActiveEpisode.parse(JSON.parse(@episode.to_h.to_json))
  end
end
