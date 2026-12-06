# frozen_string_literal: true

require_relative "field_unavailable_replay"

# Carries the same documented pending through the pauses and back into the job.
# Fixed probes also cover the wrong move with otherwise valid tool evidence.
module FieldTurnActivityReplay
  QUESTION = "¿Qué indicaba AX1 al detenerse la compuerta?"
  SYMPTOM = "La compuerta se detiene antes de terminar el ciclo."
  PAUSES = [ "Voy subiendo, dame un segundo.", "Listo, gracias.", "Ya llegué a sala, espera que abro el tablero." ].freeze
  MIXED = "Un segundo. El indicador AX1 quedó apagado y en el historial salió la alarma CF-05."

  module_function

  def run(directory)
    FileUtils.mkdir_p(directory.parent)
    Dir.mkdir(directory)
    episode = FieldUnavailableReplay.initial_episode(question: QUESTION, why: "Distingue qué estado se observó al detenerse la compuerta.")
    episode.assign_goal!(SYMPTOM, correlation_id: episode.opened_by)
    episode.append_observation!(SYMPTOM, correlation_id: episode.opened_by)
    session = FieldCases::TurnContext.new(conversation_history: [
      { "role" => "user", "content" => SYMPTOM, "correlation_id" => episode.opened_by },
      { "role" => "assistant", "content" => QUESTION, "correlation_id" => episode.pending_question.fetch("asked_cid") }
    ])
    results = [ *PAUSES, MIXED ].map.with_index(1) do |message, index|
      before = episode.to_h.deep_dup
      row = live_turn(directory.join("turn-#{index}"), episode, session, message)
      episode = Rag::ActiveEpisode.parse(JSON.parse(JSON.generate(episode.to_h)))
      passed = if index <= PAUSES.size
        row["route"] == "meta" && !row["retrieval"] && row["query"].nil? && episode.to_h == before
      else
        row["route"] != "meta" && row["retrieval"] && episode.fact("fault_code")&.dig("value") == "CF-05" &&
          Rag::AnswerContract.part_state(episode, "p1") == "complete" &&
          episode.observations.any? { |observation| observation["text"].include?("AX1 quedó apagado") }
      end
      row.merge("unchanged" => episode.to_h == before, "passed" => passed)
    end
    probes = [ unavailable_probe, identity_probe ]
    summary = { "live" => results, "validator_probes" => probes, "passed" => (results + probes).all? { |row| row.fetch("passed") } }
    FieldIdentityReplay.write_json(directory, "summary", summary)
    summary
  end

  def live_turn(folder, episode, session, message)
    cid = FieldCases::Payload.correlation_for("text")
    session.conversation_history += [ { "role" => "user", "content" => message, "correlation_id" => cid } ]
    result = nil
    decision = nil
    query = nil
    events = Rag::ValidationCapture.capture do
      Rag::ValidationCapture.with_turn(cid) do
        result = Rag::TurnInterpreter.call(turn: message, episode:, viewer_account: nil, correlation_id: cid, session:)
        perception = result.perception
        if perception&.valid
          decision = Rag::RoutePolicy.call(previous: episode, perception:, focus_count: 0, turn: message)
          Rag::WorkContextReducer.apply!(episode:, perception:, decision:, turn: message, correlation_id: cid, now: Time.current)
          query = Rag::QueryComposer.call(state: episode, turn: message, perception:, decision:)
        end
      end
    end
    if decision&.clarification.present?
      session.conversation_history += [ { "role" => "assistant", "content" => decision.clarification, "correlation_id" => cid } ]
    end
    FieldIdentityReplay.write_json(folder, "capture", Rag::ValidationCapture.export_capture(events, folder, run_id: cid))
    FieldIdentityReplay.write_json(folder, "reloaded_state", episode.to_h)
    raw = events.reverse.find { |event| event["kind"] == "interpreter_raw" }&.dig("tool_input")
    {
      "message" => message, "raw_move" => raw&.dig("move"), "move" => result&.perception&.move, "route" => decision&.decision,
      "retrieval" => decision&.performs_retrieval?, "query" => query, "pending" => episode.pending_question&.dig("question"),
      "reply_states" => episode.replies.pluck("state"), "fault_code" => episode.fact("fault_code")&.dig("value"),
      "interpreter_status" => result&.status
    }
  end

  def unavailable_probe
    episode = FieldUnavailableReplay.initial_episode
    raw = FieldUnavailableReplay.unavailable_payload(episode, alternative: nil, blocked: false)
    raw["replies"].sole.delete("next_question")
    raw.merge!("move" => "meta", "observations" => [])
    route = apply_probe(episode, FieldUnavailableReplay::DECLARATION, raw)
    state = Rag::AnswerContract.part_state(episode, "p1")
    { "kind" => "unavailable_answer", "route" => route.decision, "stored" => state, "passed" => state == "unknown" && !route.meta? }
  end

  def identity_probe
    episode = FieldUnavailableReplay.initial_episode
    raw = FieldUnavailableReplay.unavailable_payload(episode, alternative: nil, blocked: false)
    raw.merge!("move" => "meta", "replies" => [], "observations" => [],
      "identities" => [ { "span" => "GECB", "act" => "assert", "slot_hint" => "controller" } ])
    route = apply_probe(episode, "Un segundo. El controlador es GECB.", raw)
    controller = episode.fact("controller")&.dig("value")
    { "kind" => "controller_report", "route" => route.decision, "stored" => controller, "passed" => controller == "GECB" && !route.meta? }
  end

  def apply_probe(episode, message, raw)
    cid = FieldCases::Payload.correlation_for("text")
    parsed = Rag::NumberedPerception.new(raw, spans: Rag::TurnSpans.new(message), episode:, turn: message, explicit_case: true)
    perception = Rag::TurnPerception.build(raw, turn: message, episode:, catalog: Rag::DocumentIdentityCatalog.current,
      viewer_account: nil, indexed: parsed)
    route = Rag::RoutePolicy.call(previous: episode, perception:, focus_count: 0, turn: message)
    Rag::WorkContextReducer.apply!(episode:, perception:, decision: route, turn: message, correlation_id: cid, now: Time.current)
    route
  end
end
