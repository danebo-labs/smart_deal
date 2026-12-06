# frozen_string_literal: true

require_relative "field_identity_replay"

# The published question, reducer, ledger and next-step policy are real. The
# competing draft is intentionally frozen so it cannot hide a dropped option.
module FieldUnavailableReplay
  QUESTION = "¿Qué borne figuraba asignado al cable en el diagrama previo de esta instalación?"
  DECLARATION = "No tengo el diagrama previo de esta instalación. Sí puedo leer la etiqueta original del cable, que se puso antes del cambio e indica el borne al que iba."
  CURRENT_LABEL = "La etiqueta original del cable dice AX7."

  module_function

  def run(directory)
    FileUtils.mkdir_p(directory.parent)
    Dir.mkdir(directory)
    episode = initial_episode
    session = FieldCases::TurnContext.new(conversation_history: [
      { "role" => "assistant", "content" => QUESTION, "correlation_id" => episode.pending_question.fetch("asked_cid") }
    ])
    first = run_turn(directory.join("turn-1"), episode, session, DECLARATION, draft: repeat_reference)
    second = run_turn(directory.join("turn-2"), first.fetch(:episode), session, CURRENT_LABEL, draft: repeat_reference)
    missing = first.fetch(:summary)
    answered = second.fetch(:summary)
    passed = missing.fetch("states").include?("unknown") && missing.fetch("unverified").any? { |text| DECLARATION.include?(text) } &&
      missing["next_question"].to_s.downcase.include?("etiqueta") && missing["pending"] == missing["next_question"] &&
      answered.fetch("states").include?("unknown") && answered.fetch("states").include?("complete") && answered["pending"].nil? &&
      answered["reason"] == "unavailable_question"
    result = { "live" => [ missing, answered ], "validator_probe" => validator_probe, "passed" => passed }
    result["passed"] &&= result["validator_probe"].fetch("passed")
    FieldIdentityReplay.write_json(directory, "summary", result)
    result
  end

  def run_turn(folder, episode, session, message, draft:)
    cid = FieldCases::Payload.correlation_for("text")
    outcome = nil
    decision = nil
    error = nil
    interpreted = nil
    session.conversation_history += [ { "role" => "user", "content" => message, "correlation_id" => cid } ]
    texts = session.conversation_history.select { |row| row["role"] == "user" }.reverse.pluck("content")
    trace = Rag::ValidationCapture.capture do
      Rag::ValidationCapture.with_turn(cid) do
        interpreted = Rag::TurnInterpreter.call(turn: message, episode:, viewer_account: nil, correlation_id: cid, session:)
        perception = interpreted.perception
        if perception&.valid
          route = Rag::RoutePolicy.call(previous: episode, perception:, focus_count: 0, turn: message)
          Rag::WorkContextReducer.apply!(episode:, perception:, decision: route, turn: message, correlation_id: cid, now: Time.current)
          outcome = Rag::CheckOutcome.new(episode:, session:, correlation_id: cid,
            perception_move: perception.move, report: episode.answer_report)
          decision = Rag::NextStep.new(episode:, outcome:, diagnosis: perception.diagnosis, sources: [],
            technician_texts: texts, photo_context: nil, correlation_id: cid, locale: :es).call(draft)
          error = Rag::ActiveEpisodeTurn.apply_next_step!(episode, decision, cid)
        end
      end
    end
    published = decision&.publish("La comprobación quedó registrada.", locale: :es)
    session.conversation_history += [ { "role" => "assistant", "content" => published, "correlation_id" => cid } ] if published
    reloaded = Rag::ActiveEpisode.parse(JSON.parse(JSON.generate(episode.to_h)))
    FieldIdentityReplay.write_json(folder, "capture", Rag::ValidationCapture.export_capture(trace, folder, run_id: cid))
    FieldIdentityReplay.write_json(folder, "reloaded_state", reloaded.to_h)
    summary = {
      "states" => reloaded.replies.pluck("state"), "unverified" => Array(outcome&.unverified).map(&:text),
      "next_question" => decision&.line, "pending" => reloaded.pending_question&.dig("question"),
      "published" => published, "action" => decision&.action, "reason" => decision&.reason,
      "interpreter_status" => interpreted&.status, "apply_error" => error
    }
    { episode: reloaded, summary: summary }
  end

  def initial_episode(purpose: "diagnostic", question: QUESTION,
                      why: "La referencia anterior de este equipo permite distinguir cuál fue el cambio antes de elegir una corrección.")
    now = Time.current
    cid = FieldCases::Payload.correlation_for("text")
    episode = Rag::ActiveEpisode.open(correlation_id: cid, now:)
    pending = { "type" => "documented_context", "question" => question, "purpose" => purpose, "targets" => [], "why" => why }
    error = Rag::ActiveEpisodeTurn.apply_next_step!(episode, Rag::NextStep::Decision.new(action: :new, pending:,
      line: question, deferral: nil, reason: nil), cid)
    raise error if error

    episode
  end

  def repeat_reference
    Rag::FollowupQuestion.extract(%(<seguimiento accion="nueva" finalidad="diagnostico" origen="terreno">#{QUESTION}</seguimiento>))
  end

  def validator_probe
    episode = initial_episode
    alternative = "¿Qué borne indica la etiqueta original del cable?"
    raw = unavailable_payload(episode, alternative:, blocked: true)
    parsed = Rag::NumberedPerception.new(raw, spans: Rag::TurnSpans.new(DECLARATION), episode:, turn: DECLARATION, explicit_case: true)
    reply = parsed.replies.sole
    { "raw" => raw.fetch("replies").sole, "accepted" => reply.except("indexed_spans"),
      "passed" => reply["next_question"] == alternative && reply["blocks_intervention"] == true }
  end

  def unavailable_payload(episode, alternative:, blocked:)
    part = episode.pending_question.fetch("parts").sole.fetch("id")
    {
      "move" => "answer_pending", "clarification_target" => nil, "identities" => [], "observations" => [ 1 ],
      "new_work_evidence" => -1, "checks" => [], "search" => [],
      "symptom" => { "status" => "undetermined", "symptom_span" => -1, "test_span" => -1 },
      "replies" => [ { "part_id" => part, "state" => "unknown", "spans" => [ 0 ], "missing" => [],
                       "next_question" => alternative, "blocks_intervention" => blocked } ]
    }
  end
end
